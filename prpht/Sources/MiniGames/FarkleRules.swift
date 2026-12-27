//
//  FarkleRules.swift
//  prpht
//
//  Scoring for Farkle, kept as free functions so the solo game, the
//  head-to-head match and the simulated opponent are all scored by identical
//  code rather than three near-copies.
//
//  House rules, which vary a lot between tables — these are the common ones:
//
//    single 1 .................. 100        single 5 ................. 50
//    three 1s ................. 1000        three of any other ....... face x 100
//    each die past the third ............... doubles the set again
//    straight 1-6 ............. 1500        three pairs ............. 1500
//    two triplets ............. 2500
//
//  Every die in a kept selection has to take part in something. Rolling no
//  scoring dice at all is a farkle and the whole turn is lost.
//

import Foundation

enum FarkleRules {

    /// Points a banked turn needs to be worth its stake back. A turn banked at
    /// 500 pays 1x, 2500 pays 5x, and the 10x ceiling arrives at 5000.
    static let pointsPerStake: Double = 500
    static let maximumMultiplier: Double = 10

    /// Score for a chosen set of dice — `nil` when any die in the selection
    /// takes no part, which is what makes a selection illegal rather than
    /// merely poor.
    static func score(_ dice: [Int]) -> Int? {
        guard !dice.isEmpty, dice.allSatisfy({ (1...6).contains($0) }) else { return nil }
        let counts = tally(dice)

        // Whole-hand combinations, which only exist on a full six.
        if dice.count == 6 {
            let shape = counts.filter { $0 > 0 }.sorted()
            if shape == [1, 1, 1, 1, 1, 1] { return 1500 }   // straight
            if shape == [2, 2, 2]          { return 1500 }   // three pairs
            if shape == [3, 3]             { return 2500 }   // two triplets
        }

        var total = 0
        for face in 1...6 {
            let k = counts[face - 1]
            guard k > 0 else { continue }
            if k >= 3 {
                // Each die past the third doubles the set: four 2s are 400,
                // five are 800, six are 1600.
                total += (face == 1 ? 1000 : face * 100) * (1 << (k - 3))
            } else if face == 1 {
                total += 100 * k
            } else if face == 5 {
                total += 50 * k
            } else {
                return nil   // a die that scores nothing
            }
        }
        return total
    }

    /// Whether a throw scores at all. A throw that doesn't is a farkle.
    static func hasScoring(_ dice: [Int]) -> Bool {
        let counts = tally(dice)
        if counts[0] > 0 || counts[4] > 0 { return true }           // any 1 or 5
        if counts.contains(where: { $0 >= 3 }) { return true }      // any set
        // 2-2-3-3-4-4 is three pairs and holds neither a 1, a 5, nor a set.
        if dice.count == 6, counts.filter({ $0 > 0 }).sorted() == [2, 2, 2] { return true }
        return false
    }

    /// Highest-scoring legal selection, as indices into `dice`. Ties break
    /// toward using fewer dice, which leaves more of them to throw again.
    /// Drives the "take the lot" helper and the simulated opponent.
    static func bestKeep(_ dice: [Int]) -> (indices: [Int], score: Int) {
        var bestIndices: [Int] = []
        var bestScore = 0
        guard dice.count <= 6 else { return ([], 0) }

        for mask in 1..<(1 << dice.count) {
            var indices: [Int] = []
            for i in 0..<dice.count where mask >> i & 1 == 1 { indices.append(i) }
            guard let s = score(indices.map { dice[$0] }) else { continue }
            if s > bestScore || (s == bestScore && indices.count < bestIndices.count) {
                bestScore = s
                bestIndices = indices
            }
        }
        return (bestIndices, bestScore)
    }

    /// What a banked turn is worth, as a multiple of the stake.
    static func multiplier(for points: Int) -> Double {
        min(maximumMultiplier, (Double(points) / pointsPerStake * 100).rounded() / 100)
    }

    private static func tally(_ dice: [Int]) -> [Int] {
        var counts = [Int](repeating: 0, count: 6)
        for d in dice where (1...6).contains(d) { counts[d - 1] += 1 }
        return counts
    }
}
