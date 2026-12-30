//
//  Kokoro-tts-lib
//
import Foundation
import MLX
import MLXNN

/// Bidirectional LSTM with pre-transposed weights, pre-fused biases,
/// O(N) backward sequence accumulation, and no wasted cell-history stacking.
class LSTM: Module {
  let inputSize: Int
  let hiddenSize: Int
  let hasBias: Bool
  let batchFirst: Bool

  // Pre-transposed forward weights & fused bias
  let wxForwardT: MLXArray
  let whForwardT: MLXArray
  let biasForward: MLXArray?

  // Pre-transposed backward weights & fused bias
  let wxBackwardT: MLXArray
  let whBackwardT: MLXArray
  let biasBackward: MLXArray?

  init(
    inputSize: Int,
    hiddenSize: Int,
    bias: Bool = true,
    batchFirst: Bool = true,
    wxForward: MLXArray,
    whForward: MLXArray,
    biasIhForward: MLXArray? = nil,
    biasHhForward: MLXArray? = nil,
    wxBackward: MLXArray,
    whBackward: MLXArray,
    biasIhBackward: MLXArray? = nil,
    biasHhBackward: MLXArray? = nil
  ) {
    self.inputSize = inputSize
    self.hiddenSize = hiddenSize
    self.hasBias = bias
    self.batchFirst = batchFirst

    let wxfT = wxForward.transposed()
    let whfT = whForward.transposed()
    let bf: MLXArray? = (biasIhForward != nil && biasHhForward != nil)
      ? (biasIhForward! + biasHhForward!)
      : nil

    let wxbT = wxBackward.transposed()
    let whbT = whBackward.transposed()
    let bb: MLXArray? = (biasIhBackward != nil && biasHhBackward != nil)
      ? (biasIhBackward! + biasHhBackward!)
      : nil

    self.wxForwardT = wxfT
    self.whForwardT = whfT
    self.biasForward = bf

    self.wxBackwardT = wxbT
    self.whBackwardT = whbT
    self.biasBackward = bb

    super.init()

    var toEval: [MLXArray] = [wxfT, whfT, wxbT, whbT]
    if let bf { toEval.append(bf) }
    if let bb { toEval.append(bb) }
    MLX.eval(toEval)
  }

  /// Process sequence in forward direction. Returns (allHidden [B, T, H], finalCell [B, H]).
  private func forwardDirection(
    _ x: MLXArray,
    hidden: MLXArray? = nil,
    cell: MLXArray? = nil
  ) -> (MLXArray, MLXArray) {
    let xProj: MLXArray
    if let biasForward {
      xProj = MLX.addMM(biasForward, x, wxForwardT)
    } else {
      xProj = MLX.matmul(x, wxForwardT)
    }

    let seqLen = x.shape[x.shape.count - 2]
    var allHidden: [MLXArray] = []
    allHidden.reserveCapacity(seqLen)

    var currentHidden = hidden ?? MLXArray.zeros([x.shape[0], hiddenSize])
    var currentCell = cell ?? MLXArray.zeros([x.shape[0], hiddenSize])

    for idx in 0 ..< seqLen {
      let ifgo = MLX.addMM(xProj[0..., idx, 0...], currentHidden, whForwardT)
      let gates = MLX.split(ifgo, parts: 4, axis: -1)
      let i = MLX.sigmoid(gates[0])
      let f = MLX.sigmoid(gates[1])
      let g = MLX.tanh(gates[2])
      let o = MLX.sigmoid(gates[3])

      currentCell = f * currentCell + i * g
      currentHidden = o * MLX.tanh(currentCell)
      allHidden.append(currentHidden)
    }

    return (MLX.stacked(allHidden, axis: -2), currentCell)
  }

  /// Process sequence in backward direction. Returns (allHidden [B, T, H], finalCell [B, H]).
  private func backwardDirection(
    _ x: MLXArray,
    hidden: MLXArray? = nil,
    cell: MLXArray? = nil
  ) -> (MLXArray, MLXArray) {
    let xProj: MLXArray
    if let biasBackward {
      xProj = MLX.addMM(biasBackward, x, wxBackwardT)
    } else {
      xProj = MLX.matmul(x, wxBackwardT)
    }

    let seqLen = x.shape[x.shape.count - 2]
    var allHidden: [MLXArray] = []
    allHidden.reserveCapacity(seqLen)

    var currentHidden = hidden ?? MLXArray.zeros([x.shape[0], hiddenSize])
    var currentCell = cell ?? MLXArray.zeros([x.shape[0], hiddenSize])

    for idx in stride(from: seqLen - 1, through: 0, by: -1) {
      let ifgo = MLX.addMM(xProj[0..., idx, 0...], currentHidden, whBackwardT)
      let gates = MLX.split(ifgo, parts: 4, axis: -1)
      let i = MLX.sigmoid(gates[0])
      let f = MLX.sigmoid(gates[1])
      let g = MLX.tanh(gates[2])
      let o = MLX.sigmoid(gates[3])

      currentCell = f * currentCell + i * g
      currentHidden = o * MLX.tanh(currentCell)
      allHidden.append(currentHidden)
    }

    allHidden.reverse()
    return (MLX.stacked(allHidden, axis: -2), currentCell)
  }

  func callAsFunction(
    _ x: MLXArray,
    hiddenForward: MLXArray? = nil,
    cellForward: MLXArray? = nil,
    hiddenBackward: MLXArray? = nil,
    cellBackward: MLXArray? = nil
  ) -> (MLXArray, ((MLXArray, MLXArray), (MLXArray, MLXArray))) {
    let input = (x.ndim == 2) ? x.expandedDimensions(axis: 0) : x

    let (forwardHidden, forwardCell) = forwardDirection(
      input,
      hidden: hiddenForward,
      cell: cellForward
    )

    let (backwardHidden, backwardCell) = backwardDirection(
      input,
      hidden: hiddenBackward,
      cell: cellBackward
    )

    let output = MLX.concatenated([forwardHidden, backwardHidden], axis: -1)

    return (
      output,
      (
        (forwardHidden[0..., -1, 0...], forwardCell),
        (backwardHidden[0..., 0, 0...], backwardCell)
      )
    )
  }
}
