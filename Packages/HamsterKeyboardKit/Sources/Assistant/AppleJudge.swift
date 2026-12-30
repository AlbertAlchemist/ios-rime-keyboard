import Foundation
import NaturalLanguage
#if canImport(FoundationModels)
import FoundationModels
#endif

/// 让 Apple 智能看着上文，在读音相同的几种写法里挑一个。
///
/// 只挑不写：写法都由输入法给出，模型只回答第几个，不会冒出没打过的字。
/// 试过让它按拼音接着往下写，60 句只对 41 句；「的地得、在再」交给它也常改坏，所以不问。
enum AppleJudge {
  private static let persons: [Character] = ["他", "她", "它"]

  /// 供选择的写法，第一个是输入法原来的首选。只有一种时不用问
  /// 整句只给三个：给五个时更容易挑错。只打声母时想要的词常排在后面，多给几个，再多又开始挑错
  static func options(first: String, others: [String], homophones: [String] = [], isFull: Bool = true) -> [String] {
    let limit = first.count >= sentence ? 3 : isFull ? 5 : 9
    var result = [first]
    if let person = first.first(where: persons.contains) {
      result += persons.filter { $0 != person }.map { new in String(first.map { $0 == person ? new : $0 }) }
    }
    for text in others + homophones where text.count == first.count && !result.contains(text) && result.count < limit
      && text.unicodeScalars.allSatisfy(\.properties.isIdeographic) { result.append(text) }
    return result
  }

  static func onlyPersonDiffers(_ a: String, _ b: String) -> Bool {
    a.count == b.count && zip(a, b).allSatisfy { $0 == $1 || (persons.contains($0) && persons.contains($1)) }
  }

  /// 这么多字以上算整句
  static let sentence = 4

  /// 切成词，返回每个词是第几个字到第几个字
  static func words(in text: String) -> [Range<Int>] {
    let tokenizer = NLTokenizer(unit: .word)
    tokenizer.setLanguage(.simplifiedChinese)
    tokenizer.string = text
    return tokenizer.tokens(for: text.startIndex ..< text.endIndex).map {
      text.distance(from: text.startIndex, to: $0.lowerBound) ..< text.distance(from: text.startIndex, to: $0.upperBound)
    }
  }

  static func isRefusal(_ error: String) -> Bool {
    let error = error.lowercased()
    return ["unsafe", "guardrail", "refusal"].contains { error.contains($0) }
  }

  /// 去掉内嵌显示的、正在打的拼音
  static func withoutTyping(_ text: String, typing: String) -> String {
    !typing.isEmpty && text.hasSuffix(typing) ? String(text.dropLast(typing.count)) : text
  }

  /// 上文只留最近的一两句
  static func context(_ text: String, typing: String) -> String {
    String(withoutTyping(text, typing: typing).suffix(60)).replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
  }

  static let instructions = """
  选出接在上文后面的一句，只回答编号。女性用她，男性用他，动物和东西用它；上文看不出是谁就用他。
  上文：我姐姐到了 → 她在门口
  上文：空调坏了 → 它不制冷
  上文：今天放假 → 他还在睡
  """

  static func prompt(context: String, options: [String]) -> String {
    "上文：\(context)\n" + options.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n") + "\n编号："
  }

  /// 能不能用；不能用时说明原因
  static var problem: String? {
    #if canImport(FoundationModels)
    if #available(iOS 26.0, macOS 26.0, *) {
      switch SystemLanguageModel.default.availability {
      case .available: return nil
      case .unavailable(.deviceNotEligible): return "这台设备不支持 Apple 智能"
      case .unavailable(.appleIntelligenceNotEnabled): return "系统设置里没有打开 Apple 智能"
      case .unavailable(.modelNotReady): return "系统还在准备模型，过一会儿再试"
      case .unavailable: return "Apple 智能暂时不能用"
      }
    }
    #endif
    return "需要 iOS 26 或更新的系统"
  }

  /// 正着、倒着各问一遍，两次一致才算数。单问一遍时它偏爱某个位置，常把对的改错
  static func choose(context: String, options: [String]) async throws -> String? {
    #if canImport(FoundationModels)
    if #available(iOS 26.0, macOS 26.0, *) {
      async let forward = ask(context, options)
      async let backward = ask(context, options.reversed())
      let (one, two) = try await (forward, backward)
      return one == two ? one : nil
    }
    #endif
    return nil
  }

  #if canImport(FoundationModels)
  @available(iOS 26.0, macOS 26.0, *)
  static let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)

  @available(iOS 26.0, macOS 26.0, *)
  static func warmUp() { LanguageModelSession(model: model, instructions: instructions).prewarm() }

  @available(iOS 26.0, macOS 26.0, *)
  private static func ask(_ context: String, _ options: [String]) async throws -> String? {
    let schema = try GenerationSchema(root: DynamicGenerationSchema(name: "N", anyOf: (1 ... options.count).map(String.init)), dependencies: [])
    let reply = try await LanguageModelSession(model: model, instructions: instructions).respond(
      to: prompt(context: context, options: options), schema: schema, includeSchemaInPrompt: false,
      options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 5))
    guard let number = Int(try reply.content.value(String.self)), options.indices.contains(number - 1) else { return nil }
    return options[number - 1]
  }
  #endif
}

/// 给 App 的设置页用
public enum AppleIntelligence {
  public static var problem: String? { AppleJudge.problem }
}
