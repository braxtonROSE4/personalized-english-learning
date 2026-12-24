import Foundation
import AVFoundation
import ImageIO
struct Shot:Decodable {
  struct Line:Decodable { let ms:Int }
  let line:Line,video:String,file:String
}
let inputs = try JSONDecoder().decode([Shot].self, from:Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[1])))
let grouped = Dictionary(grouping:inputs,by:{$0.video})
await withTaskGroup(of:Void.self){ group in
 var active=0
 for (link,items) in grouped {
  guard let url = URL(string:link),url.scheme=="https", ["cdn.cs50.net","video.fosdem.org","cdn.media.ccc.de"].contains(url.host ?? "") else{continue}
  if active>=5 { await group.next();active-=1 }
  active+=1
  group.addTask{
    let gen=AVAssetImageGenerator(asset:AVURLAsset(url:url))
    gen.maximumSize=CGSize(width:840,height:520)
    gen.requestedTimeToleranceBefore=CMTime(value:100,timescale:1000)
    gen.requestedTimeToleranceAfter=gen.requestedTimeToleranceBefore
    for item in items.sorted(by:{$0.line.ms<$1.line.ms}){
      if FileManager.default.fileExists(atPath:item.file) {continue}
      guard item.file.range(of:"^frames/[a-f0-9]{64}\\.jpg$",options:.regularExpression) != nil else{continue}
      do{
        let r=try await gen.image(at:CMTime(value:Int64(item.line.ms),timescale:1000))
        guard abs(r.actualTime.seconds-Double(item.line.ms)/1000)<0.12, r.image.width>=320 else{continue}
        let dest=URL(fileURLWithPath:item.file)
        if let file=CGImageDestinationCreateWithURL(dest as CFURL,"public.jpeg" as CFString,1,nil){
          CGImageDestinationAddImage(file,r.image,[kCGImageDestinationLossyCompressionQuality:0.89] as CFDictionary)
          if CGImageDestinationFinalize(file){print(item.file,r.actualTime.seconds);fflush(stdout)}
        }
      }catch{print("failed",link,error.localizedDescription);fflush(stdout);break}
    }
  }
 }
}
