//
//  Kokoro-tts-lib
//
import Foundation
import MLX
import MLXNN

/// Conv1d with weight normalization pre-fused once at initialization.
/// Eliminates ~85 redundant L2-norm + transpose + bias-reshape graph ops per chunk
/// while remaining numerically identical (FP32) to dynamic weight normalization.
class ConvWeighted: Module {
  let fusedWeight: MLXArray
  let fusedWeightT: MLXArray
  let reshapedBias: MLXArray?

  let stride: Int
  let padding: Int
  let dilation: Int
  let outputPadding: Int
  let groups: Int

  init(
    weightG: MLXArray,
    weightV: MLXArray,
    bias: MLXArray?,
    stride: Int = 1,
    padding: Int = 1,
    dilation: Int = 1,
    outputPadding: Int = 0,
    groups: Int = 1
  ) {
    self.stride = stride
    self.padding = padding
    self.dilation = dilation
    self.outputPadding = outputPadding
    self.groups = groups

    let weight = Self.weightNorm(weightV: weightV, weightG: weightG, dim: 0)
    let weightT = weight.transposed()
    let b = bias?.reshaped([1, 1, -1])

    self.fusedWeight = weight
    self.fusedWeightT = weightT
    self.reshapedBias = b

    super.init()

    if let b {
      MLX.eval(weight, weightT, b)
    } else {
      MLX.eval(weight, weightT)
    }
  }

  private static func weightNorm(
    weightV: MLXArray,
    weightG: MLXArray,
    dim: Int? = nil
  ) -> MLXArray {
    let rank = weightV.shape.count
    var axes = Array(0 ..< rank)
    if let dim {
      let adjustedDim = dim < 0 ? dim + rank : dim
      if adjustedDim != -1 {
        axes.removeAll(where: { $0 == adjustedDim })
      }
    }
    let normV = MLX.sqrt(MLX.sum(weightV * weightV, axes: axes, keepDims: true))
    return (weightV / (normV + 1e-7)) * weightG
  }

  public func callAsFunction(_ x: MLXArray, conv: (MLXArray, MLXArray, Int, Int, Int, Int, StreamOrDevice) -> MLXArray) -> MLXArray {
    let weightToUse = (x.shape.last == fusedWeight.shape.last || groups > 1) ? fusedWeight : fusedWeightT
    let result = conv(x, weightToUse, stride, padding, dilation, groups, .default)
    if let reshapedBias {
      return result + reshapedBias
    }
    return result
  }

  public func callAsFunction(_ x: MLXArray, conv: (MLXArray, MLXArray, Int, Int, Int, Int, Int, StreamOrDevice) -> MLXArray) -> MLXArray {
    let weightToUse = (x.shape.last == fusedWeight.shape.last || groups > 1) ? fusedWeight : fusedWeightT
    let result = conv(x, weightToUse, stride, padding, dilation, outputPadding, groups, .default)
    if let reshapedBias {
      return result + reshapedBias
    }
    return result
  }
}
