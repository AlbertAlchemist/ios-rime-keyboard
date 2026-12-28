//
//  PinyinModel.swift
//
//  全拼音节的使用频率，用来判断一串拼音通不通顺、下一个字母大概是什么。
//  只在按键纠错里用，不影响词库和候选的排序。
//

import Foundation

public enum PinyinModel {
  /// 音节与它的使用频率（十万分之几）
  private static let table = """
  a455 ai93 an98 ang2 ao17 ba1066 bai38 ban128 bang42 bao80 bei695 ben68 beng10 bi356 bian116 biang1 biao37
  bie44 bin3 bing286 bo24 bu343 ca6 cai220 can10 cang11 cao20 ce14 cei1 cen1 ceng53 cha70 chai9 chan12 chang81
  chao64 che66 chen26 cheng105 chi105 chong29 chou27 chu146 chua1 chuai3 chuan49 chuang14 chui31 chun40 chuo11
  ci153 cong759 cou5 cu11 cuan3 cui9 cun23 cuo20 da347 dai129 dan989 dang256 dao689 de7000 dei58 den1 deng742
  di410 dia1 dian249 diao36 die16 ding33 diu9 dong52 dou731 du164 duan47 dui1102 dun26 duo280 e33 ei10 en27
  eng19 er1109 fa86 fan76 fang80 fei108 fen223 feng40 fo3 fou2 fu73 ga5 gai156 gan99 gang67 gao184 ge502 gei345
  gen280 geng244 gong59 gou50 gu52 gua27 guai16 guan45 guang46 gui52 gun7 guo237 ha31 hai398 han49 hang11 hao355
  he3932 hei46 hen169 heng11 hong24 hou525 hu42 hua134 huai10 huan72 huang20 hui645 hun21 huo435 ji520 jia168
  jian156 jiang466 jiao194 jie116 jin164 jing60 jiong4 jiu1194 ju77 juan25 jue12 jun55 ka38 kai59 kan325 kang13
  kao143 ke305 kei1 ken10 keng23 kong18 kou29 ku42 kua17 kuai98 kuan45 kuang12 kui13 kun4 kuo2 la142 lai567
  lan35 lang14 lao66 le3226 lei119 leng10 li606 lia10 lian170 liang72 liao28 lie14 lin18 ling55 liu56 lo3 long14
  lou18 lu58 luan15 lue11 lun40 luo36 lv35 lve11 ma488 mai181 man46 mang10 mao41 me90 mei191 men140 meng32 mi70
  mian32 miao62 mie6 min7 ming62 miu1 mo39 mou67 mu26 na458 nai15 nan48 nang1 nao12 ne482 nei84 nen3 neng424
  ni918 nian1040 niang4 niao12 nie11 nin52 ning6 niu20 nong15 nou1 nu5 nuan4 nue3 nuo7 nv18 nve3 o105 ou10 pa39
  pai86 pan20 pang12 pao57 pei32 pen22 peng16 pi28 pian85 piao18 pie2 pin17 ping33 po20 pou1 pu17 qi390 qia5
  qian299 qiang81 qiao19 qie147 qin32 qing106 qiong10 qiu59 qu670 quan99 que220 qun25 ran8 rang315 rao7 re17
  ren847 reng27 ri185 rong6 rou27 ru174 rua1 ruan8 rui4 run3 ruo43 sa9 sai11 san85 sang5 sao6 se10 sen2 seng1
  sha67 shai7 shan32 shang762 shao70 she26 shei61 shen59 sheng61 shi4119 shou108 shu167 shua45 shuai19 shuan2
  shuang32 shui87 shun6 shuo492 si111 song42 sou18 su17 suan50 sui161 sun8 suo143 ta1522 tai76 tan45 tang44
  tao33 te10 tei1 teng10 ti112 tian112 tiao59 tie31 ting122 tong68 tou58 tu110 tuan12 tui41 tun7 tuo18 wa30
  wai69 wan305 wang92 wei689 wen109 weng2 wo1638 wu136 xi84 xia279 xian237 xiang546 xiao224 xie155 xin140
  xing136 xiong16 xiu23 xu39 xuan70 xue89 xun10 ya101 yan67 yang37 yao534 ye1315 yi743 yin102 ying67 yo6 yong515
  you1528 yu1003 yuan259 yue453 yun27 za25 zai2935 zan46 zang5 zao39 ze132 zei9 zen1 zeng4 zha21 zhai14 zhan117
  zhang71 zhao133 zhe756 zhen90 zheng67 zhi388 zhong975 zhou41 zhu124 zhua13 zhuai3 zhuan60 zhuang34 zhui14
  zhun8 zhuo7 zi128 zong42 zou71 zu53 zuan6 zui158 zun3 zuo458
  """

  private static let syllables: [String: Double] = {
    var result: [String: Double] = [:]
    for item in table.split(whereSeparator: { $0.isWhitespace }) {
      result[String(item.prefix { $0.isLetter })] = Double(item.drop { $0.isLetter })! / 100_000
    }
    return result
  }()

  /// 以某串字母开头的所有音节合起来的频率；空串是 1
  private static let prefixes: [String: Double] = {
    var result: [String: Double] = [:]
    for (syllable, weight) in syllables {
      for count in 0 ... syllable.count { result[String(syllable.prefix(count)), default: 0] += weight }
    }
    return result
  }()

  private static let longest = 6
  /// 只打声母（简拼）的代价。有人习惯这样打，所以不算错，只是可能性低
  private static let shorthand = 0.02

  /// 每个位置之前的字母能完整切成音节的可能性。首项是 1
  private static func splits(_ letters: [Character], allowShorthand: Bool) -> [Double] {
    var scores = [Double](repeating: 0, count: letters.count + 1)
    scores[0] = 1
    for start in letters.indices where scores[start] > 0 {
      if letters[start] == "'" { scores[start + 1] += scores[start]; continue }
      for end in start + 1 ... min(start + longest, letters.count) {
        let part = String(letters[start ..< end])
        guard let all = prefixes[part] else { break }
        if let weight = syllables[part] { scores[end] += scores[start] * weight }
        let isInitial = end == start + 1 || (end == start + 2 && letters[start + 1] == "h")
        if allowShorthand, isInitial { scores[end] += scores[start] * all * shorthand }
      }
    }
    return scores
  }

  /// 这串字母的通顺程度：前面都是完整音节，最后一个可以没打完。不成拼音时是 0
  public static func score(_ input: String) -> Double {
    let letters = Array(input)
    guard !letters.isEmpty else { return 0 }
    let splits = splits(letters, allowShorthand: false)
    var total = splits[letters.count]
    for start in max(0, letters.count - longest) ..< letters.count where splits[start] > 0 {
      total += splits[start] * (prefixes[String(letters[start...])] ?? 0)
    }
    return total
  }

  /// 打了 input 之后，下一个字母各有多大可能
  public static func next(after input: String) -> [Character: Double] {
    let letters = Array(input)
    let splits = splits(letters, allowShorthand: true)
    var result: [Character: Double] = [:]
    var total = 0.0
    for start in max(0, letters.count - longest) ... letters.count where splits[start] > 0 {
      let tail = String(letters[start...])
      guard start == letters.count || prefixes[tail] != nil else { continue }
      for letter in "abcdefghijklmnopqrstuvwxyz" {
        guard let weight = prefixes[tail + String(letter)] else { continue }
        result[letter, default: 0] += splits[start] * weight
        total += splits[start] * weight
      }
    }
    guard total > 0 else { return [:] }
    return result.mapValues { $0 / total }
  }
}
