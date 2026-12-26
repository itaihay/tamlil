import CryptoKit
import Foundation

/// Return the SHA-256 of `file` in lowercase hexadecimal, holding no more than a small part
/// of it in memory.
func sha256(of file: URL) throws -> String {
  let handle = try FileHandle(forReadingFrom: file)
  defer { try? handle.close() }
  var hash = SHA256()
  // Each part is released before the next is read, or a long file would
  // pile up in memory until the whole of it had been hashed.
  while try autoreleasepool(invoking: {
    guard let part = try handle.read(upToCount: 1 << 20), !part.isEmpty else { return false }
    hash.update(data: part)
    return true
  }) {}
  return hash.finalize().map { String(format: "%02x", $0) }.joined()
}
