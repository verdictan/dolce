/// Montgomery exponentiation for big-endian numbers. The modulus must be odd.
enum ModularExponentiation {
    static func power(base: [UInt8], exponent: [UInt8], modulus: [UInt8]) -> [UInt8]? {
        let limbCount = (modulus.count + 3) / 4
        guard let last = modulus.last, last & 1 == 1, base.count <= modulus.count else { return nil }
        let n = limbs(modulus, count: limbCount)
        let b = limbs(base, count: limbCount)
        guard isLess(b, n), n.dropFirst().contains(where: { $0 != 0 }) else { return nil }

        var inverse = n[0]
        for _ in 0..<5 { inverse = inverse &* (2 &- n[0] &* inverse) }
        let factor = 0 &- inverse

        var residue = [UInt32](repeating: 0, count: limbCount)
        residue[0] = 1
        for _ in 0..<(32 * limbCount) { double(&residue, modulus: n) }
        var result = residue
        for _ in 0..<(32 * limbCount) { double(&residue, modulus: n) }
        let montgomeryBase = multiply(b, residue, n, factor)

        for byte in exponent {
            for bit in (0..<8).reversed() {
                result = multiply(result, result, n, factor)
                if byte >> bit & 1 == 1 { result = multiply(result, montgomeryBase, n, factor) }
            }
        }
        var one = [UInt32](repeating: 0, count: limbCount)
        one[0] = 1
        return bytes(multiply(result, one, n, factor), count: modulus.count)
    }

    private static func limbs(_ bytes: [UInt8], count: Int) -> [UInt32] {
        var result = [UInt32](repeating: 0, count: count)
        for (index, byte) in bytes.reversed().enumerated() {
            result[index / 4] |= UInt32(byte) << (8 * (index % 4))
        }
        return result
    }

    private static func bytes(_ limbs: [UInt32], count: Int) -> [UInt8] {
        (0..<count).reversed().map { UInt8(truncatingIfNeeded: limbs[$0 / 4] >> (8 * ($0 % 4))) }
    }

    private static func isLess(_ a: [UInt32], _ b: [UInt32]) -> Bool {
        for index in a.indices.reversed() where a[index] != b[index] { return a[index] < b[index] }
        return false
    }

    private static func subtract(_ a: inout [UInt32], _ b: [UInt32]) {
        var borrow: UInt64 = 0
        for index in a.indices {
            let difference = UInt64(a[index]) &- UInt64(b[index]) &- borrow
            a[index] = UInt32(truncatingIfNeeded: difference)
            borrow = difference >> 63
        }
    }

    private static func double(_ value: inout [UInt32], modulus: [UInt32]) {
        var carry: UInt32 = 0
        for index in value.indices {
            let next = value[index] >> 31
            value[index] = value[index] << 1 | carry
            carry = next
        }
        if carry == 1 || !isLess(value, modulus) { subtract(&value, modulus) }
    }

    private static func multiply(_ a: [UInt32], _ b: [UInt32], _ n: [UInt32], _ factor: UInt32) -> [UInt32] {
        let count = n.count
        var t = [UInt32](repeating: 0, count: count + 2)
        for i in 0..<count {
            var carry: UInt64 = 0
            for j in 0..<count {
                let sum = UInt64(t[j]) + UInt64(a[j]) * UInt64(b[i]) + carry
                t[j] = UInt32(truncatingIfNeeded: sum)
                carry = sum >> 32
            }
            var sum = UInt64(t[count]) + carry
            t[count] = UInt32(truncatingIfNeeded: sum)
            t[count + 1] = UInt32(sum >> 32)

            let m = t[0] &* factor
            carry = (UInt64(t[0]) + UInt64(m) * UInt64(n[0])) >> 32
            for j in 1..<count {
                sum = UInt64(t[j]) + UInt64(m) * UInt64(n[j]) + carry
                t[j - 1] = UInt32(truncatingIfNeeded: sum)
                carry = sum >> 32
            }
            sum = UInt64(t[count]) + carry
            t[count - 1] = UInt32(truncatingIfNeeded: sum)
            t[count] = t[count + 1] + UInt32(sum >> 32)
        }
        var result = Array(t[0..<count])
        if t[count] != 0 || !isLess(result, n) { subtract(&result, n) }
        return result
    }
}
