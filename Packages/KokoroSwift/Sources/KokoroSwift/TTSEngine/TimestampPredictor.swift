//
//  Kokoro-tts-lib
//
import Foundation
import MLX
import MLXNN
import MLXUtilsLibrary

class TimestampPredictor {
  private init() {}

  /// Zero-sync CPU timestamp calculation from already-readback `[Int32]` durations.
  static func preditTimestamps(tokens: [MToken], predictionDuration dur: [Int32]) {
    guard !tokens.isEmpty, dur.count >= 3 else {
      return
    }

    let magicDivisor: Float = 80.0
    var left: Float = 0
    var right: Float = 2.0 * max(0.0, Float(dur[0]) - 3.0)
    left = right

    var i = 1
    for t in tokens {
      guard i < dur.count - 1 else {
        break
      }

      if t.phonemes == nil {
        if !t.whitespace.isEmpty {
          i += 1
          guard i < dur.count else { break }
          let d = Float(dur[i])
          left = right + d
          right = left + d
          i += 1
        }
        continue
      }

      let j = i + t.phonemes!.count
      if j >= dur.count {
        break
      }

      t.start_ts = Double(left / magicDivisor)
      var tokenDurSum: Int32 = 0
      for k in i ..< j {
        tokenDurSum &+= dur[k]
      }
      let tokenDuration = Float(tokenDurSum)
      let spaceDuration: Float = t.whitespace.isEmpty ? 0.0 : Float(dur[j])
      left = right + (2.0 * tokenDuration) + spaceDuration
      t.end_ts = Double(left / magicDivisor)
      right = left + spaceDuration
      i = j + (t.whitespace.isEmpty ? 0 : 1)
    }
  }

  static func preditTimestamps(tokens: [MToken], predictionDuration: MLXArray) {
    let dur: [Int32] = predictionDuration.asType(.int32).asArray(Int32.self)
    preditTimestamps(tokens: tokens, predictionDuration: dur)
  }
}
