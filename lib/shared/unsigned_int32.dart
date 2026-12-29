/// Multiplies the low 32 bits identically on native and JavaScript runtimes.
///
/// Splitting into 16-bit words keeps intermediate products exactly representable
/// as JavaScript numbers and preserves existing persisted content identifiers.
int multiplyUint32(int first, int second) {
  final int low = (first & 0xffff) * second;
  final int high = (((first >>> 16) * second) & 0xffff) * 0x10000;
  return (low + high) & 0xffffffff;
}
