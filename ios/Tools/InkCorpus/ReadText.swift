import Foundation
import Vision

// Read one already decoded/size-checked image at a time. Never submit to a cloud API.
while let encoded = readLine() {
  autoreleasepool {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.recognitionLanguages = ["en-US"]
    request.usesLanguageCorrection = false
    do {
      guard let data = Data(base64Encoded: encoded) else { throw CocoaError(.fileReadCorruptFile) }
      try VNImageRequestHandler(data:data).perform([request])
      let text = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator:" ")
      print(String(decoding:try JSONEncoder().encode(text),as: UTF8.self))
    } catch { print("null") }
    fflush(stdout)
  }
}
