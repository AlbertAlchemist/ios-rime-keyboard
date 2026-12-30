//
//  WordFrequency.swift
//
//  两三个字的词平常有多常用，来自白霜词库。文件由 scripts/key-tables.py 做好，用的时候映射进来，不占键盘的内存。
//

import Foundation

enum WordFrequency {
  private static let size = 7
  private static let table: NSData? = Bundle.hamsterKeyboard.url(forResource: "words", withExtension: "freq")
    .flatMap { try? NSData(contentsOf: $0, options: .mappedIfSafe) }

  /// 词频的 log10。很少用的、不是词的都是 nil
  static func of(_ word: String) -> Double? {
    let units = Array(word.utf16)
    guard let table = table, (2 ... 3).contains(units.count) else { return nil }
    let key = (units + [0]).prefix(3).flatMap { [UInt8($0 >> 8), UInt8($0 & 255)] }
    let bytes = table.bytes.assumingMemoryBound(to: UInt8.self)
    var low = 0, high = table.length / size
    while low < high {
      let middle = (low + high) / 2, row = UnsafeBufferPointer(start: bytes + middle * size, count: size)
      if row.starts(with: key) { return Double(row[size - 1]) / 40 }
      if row.prefix(6).lexicographicallyPrecedes(key) { low = middle + 1 } else { high = middle }
    }
    return nil
  }
}
