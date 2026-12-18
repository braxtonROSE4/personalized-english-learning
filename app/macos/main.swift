import Cocoa
import WebKit
import AVFoundation

let base = Bundle.main.resourceURL!
let queue = DispatchQueue(label: "practice.serial")
let voiceQueue = DispatchQueue(label: "practice.voice")
// One article can be a cached playlist, a stream of local clips or a system utterance.
final class ArticleAudio {
    let token: String
    var paused = false
    var generating = false
    var utterance: AVSpeechUtterance?
    var fraction = 0.0
    var clips: [(item: AVPlayerItem, start: Double, duration: Double)] = []
    var duration = 0.0
    var expected = 0
    var failed = false
    init(_ token: String) { self.token = token }
}

final class App: NSObject, NSApplicationDelegate, WKScriptMessageHandlerWithReply, WKNavigationDelegate, WKUIDelegate, AVSpeechSynthesizerDelegate {
    var window:NSWindow!
    var web:WKWebView!
    let child=Process(), input=Pipe(), output=Pipe(), speaker=AVSpeechSynthesizer()
    var buffer = Data()
    let voice=Process(), voiceIn=Pipe(), voiceOut=Pipe(), player=AVQueuePlayer()
    var articleAudio: ArticleAudio?
    let voiceWriter = DispatchQueue(label: "practice.voice.writer")
    typealias Reply = (Any?,String?)->Void
    var voiceBuffer=Data(), speakID=0, controlID=0
    var controls=[Int:Reply]()
    var audioReply: Reply?
    var requestedText="", requestedVoice="female", receivedPart=false
    var natural=false
    func applicationDidFinishLaunching(_ notification:Notification){
        let menu=NSMenu(), item=NSMenuItem(), edits=NSMenuItem()
        menu.addItem(item);menu.addItem(edits)
        item.submenu=NSMenu()
        item.submenu!.addItem(withTitle:"Quit English Practice",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let edit=NSMenu(title:"Edit")
        edits.submenu=edit
        for (name,cmd,k) in [("Undo","undo:","z"),("Cut","cut:","x"),("Copy","copy:","c"),("Paste","paste:","v"),("Select All","selectAll:","a"),("Close Window","performClose:","w")] {
            edit.addItem(withTitle:name,action:Selector(cmd),keyEquivalent:k)
        }
        NSApp.mainMenu=menu
        let config=WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.addScriptMessageHandler(self,contentWorld:.page,name:"practice")
        let frame=NSScreen.main?.visibleFrame ?? NSRect(x:0,y:0,width:1280,height:800)
        web=WKWebView(frame:NSRect(x:0,y:0,width:min(1160,frame.width-48),height:min(790,frame.height-66)),configuration:config)
        web.navigationDelegate=self
        web.uiDelegate=self
        window=NSWindow(contentRect:web.frame,styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        window.title="英语练习"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.backgroundColor = NSColor(srgbRed:245/255,green:241/255,blue:236/255,alpha:1)
        web.underPageBackgroundColor = window.backgroundColor
        window.minSize=NSSize(width:780,height:595)
        window.isReleasedWhenClosed=false
        window.contentView=web
        window.center()
        window.setFrameAutosaveName("practiceMain")
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
        child.standardInput=input
        child.standardOutput=output
        child.executableURL=base.appendingPathComponent("runtime/bin/python3.13")
        child.arguments=["-I","-B","-u",base.appendingPathComponent("bridge.py").path]
        do{try child.run()}catch{alert(error.localizedDescription);return}
        speaker.delegate = self
        startVoice()
        let url=base.appendingPathComponent("index.html")
        web.loadFileURL(url,allowingReadAccessTo:base)
    }
    // A small controller runs separately. Inference is opt-in.
    func startVoice(){
        signal(SIGPIPE,SIG_IGN)
        voice.standardInput=voiceIn
        voice.standardOutput=voiceOut
        voice.standardError=FileHandle.nullDevice
        voice.executableURL=base.appendingPathComponent("runtime/bin/python3.13")
        voice.arguments=["-IBu",base.appendingPathComponent("voice_host.py").path]
        guard (try? voice.run()) != nil else {return}
        voiceQueue.async{[self] in
            while let message=voiceLine(){
                DispatchQueue.main.async{self.receiveVoice(message)}
            }
            DispatchQueue.main.async{self.voiceUnavailable()}
        }
        voiceRequest(["command":"status"],reply:{_,_ in})
    }
    func voiceUnavailable(){
        natural=false
        for callback in controls.values {callback(nil,"Voice service unavailable.")}
        controls.removeAll()
        if audioReply != nil || articleAudio?.generating==true {
            receiveVoice(["id":speakID,"error":true])
        }
    }
    func sendVoice(_ x:[String:Any]){
        guard voice.isRunning, var line=try? JSONSerialization.data(withJSONObject:x) else {voiceUnavailable();return}
        line.append(10)
        let query=line
        voiceWriter.async{[self] in
            do {try voiceIn.fileHandleForWriting.write(contentsOf:query)}
            catch {DispatchQueue.main.async{self.voiceUnavailable()}}
        }
    }
    func voiceRequest(_ x:[String:Any],reply:@escaping Reply){
        let cmd=x["command"] as? String ?? ""
        if cmd=="prefetch" {
            if natural {sendVoice(["command":cmd,"texts":x["texts"] as? [String] ?? [],"voice":x["voice"] as? String ?? "female"])}
            reply("{}",nil);return
        }
        guard ["status","system","natural","download","pause","clear","delete"].contains(cmd) else {reply(nil,"Invalid request");return}
        if ["clear","delete","system","natural"].contains(cmd){stopAudio()}
        controlID+=1
        controls[controlID]=reply
        sendVoice(["command":cmd,"control":controlID])
    }
    func receiveVoice(_ x:[String:Any]){
        if let seq=x["control"] as? Int,let cb=controls.removeValue(forKey:seq){
            guard let data=x["ok"] as? [String:Any],let encoded=try? JSONSerialization.data(withJSONObject:x) else {
                cb(nil,"Voice service unavailable.");return
            }
            natural=data["mode"] as? String == "natural"
            cb(String(decoding:encoded,as:UTF8.self),nil)
            return
        }
        guard x["id"] as? Int==speakID else{return}
        if let paths=x["files"] as? [String] {
            for path in paths {play(URL(fileURLWithPath:path),expected:paths.count)}
            receivedPart=true
        }
        if let path=x["part"] as? String {
            receivedPart=true
            play(URL(fileURLWithPath:path),expected:x["count"] as? Int ?? 1)
        } else {
            articleAudio?.generating=false
            if x["error"] != nil {
                if !receivedPart {systemVoice(requestedText,requestedVoice)}
                else {articleAudio?.failed=true}
            }
        }
        audioReply?("{}",nil)
        audioReply=nil
    }
    func voiceLine()->[String:Any]?{
        while true{
            if let i=voiceBuffer.firstIndex(of:10){
                let line=Data(voiceBuffer[..<i])
                voiceBuffer.removeSubrange(...i)
                if let x=try? JSONSerialization.jsonObject(with:line) as? [String:Any] {return x}
                continue
            }
            let piece=voiceOut.fileHandleForReading.availableData
            if piece.isEmpty {return nil}
            voiceBuffer.append(piece)
        }
    }
    func stopAudio() {
        speakID += 1
        audioReply?("{}",nil)
        audioReply=nil
        if natural && voice.isRunning && (articleAudio?.generating==true || !requestedText.isEmpty) {
            sendVoice(["command":"cancel"])
        }
        requestedText=""
        articleAudio = nil
        player.pause()
        player.removeAllItems()
        speaker.stopSpeaking(at: .immediate)
    }

    func play(_ url: URL, expected: Int) {
        let item = AVPlayerItem(url: url)
        if let audio = articleAudio {
            guard let file = try? AVAudioFile(forReading: url), file.fileFormat.sampleRate > 0, file.length > 0 else {
                audio.failed = true
                return
            }
            let seconds = Double(file.length) / file.fileFormat.sampleRate
            audio.clips.append((item, audio.duration, seconds))
            audio.duration += seconds
            audio.expected = expected
        }
        player.insert(item, after: nil)
        if articleAudio?.paused != true { player.play() }
    }

    func systemVoice(_ t: String,_ kind:String) {
        let u = AVSpeechUtterance(string: t)
        let gender:AVSpeechSynthesisVoiceGender = kind=="male" ? .male : .female
        let options=AVSpeechSynthesisVoice.speechVoices().filter{$0.language.hasPrefix("en-") && $0.gender==gender}
        func rank(_ v:AVSpeechSynthesisVoice)->Int { (v.language=="en-US" ? 10 : 0)+v.quality.rawValue }
        u.voice = options.max{rank($0)<rank($1)} ?? AVSpeechSynthesisVoice(language:"en-US")
        u.rate = 0.45
        articleAudio?.utterance = u
        if articleAudio?.paused != true { speaker.speak(u) }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString range: NSRange, utterance: AVSpeechUtterance) {
        guard let audio = articleAudio, audio.utterance === utterance else { return }
        audio.fraction = Double(range.location) / Double(max(1, utterance.speechString.utf16.count))
    }
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        if articleAudio?.utterance === utterance { articleAudio = nil }
    }
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        if articleAudio?.utterance === utterance { articleAudio = nil }
    }

    // Only the active article can control the player. Stale messages cannot stop a new word.
    func articleControl(_ command: String, token: String) -> [String: Any] {
        guard let audio = articleAudio, audio.token == token else { return ["state":"ended"] }
        if command == "stop" { stopAudio(); return ["state":"ended"] }
        if audio.failed || player.currentItem?.status == .failed || player.status == .failed {
            stopAudio()
            return ["state":"failed"]
        }
        if command == "pause" && !audio.paused {
            audio.paused = true
            player.pause()
            if audio.utterance != nil { speaker.pauseSpeaking(at: .immediate) }
        } else if command == "resume" && audio.paused {
            audio.paused = false
            if let u = audio.utterance {
                if speaker.isPaused { speaker.continueSpeaking() }
                else if !speaker.isSpeaking { speaker.speak(u) }
            } else if player.currentItem != nil { player.play() }
        }
        let state = audio.paused ? "paused" : "playing"
        if audio.utterance != nil { return ["state":state, "progress":audio.fraction] }
        guard let item = player.currentItem, let i = audio.clips.firstIndex(where: { $0.item === item }) else {
            if audio.generating {
                return ["state":audio.paused ? "paused" : "preparing", "elapsed":audio.duration,
                        "progress":Double(audio.clips.count) / Double(max(1, audio.expected))]
            }
            articleAudio = nil
            return ["state":"ended"]
        }
        let clip = audio.clips[i], time = item.currentTime().seconds
        let offset = time.isFinite ? min(clip.duration, max(0, time)) : 0
        let elapsed = clip.start + offset
        let total = audio.expected == audio.clips.count ? audio.duration : 0
        let fraction = total > 0 ? elapsed / total : (Double(i) + offset / clip.duration) / Double(max(1, audio.expected))
        return ["state":state, "elapsed":elapsed, "total":total, "progress":fraction]
    }

    func speak(_ raw:String,_ kind:String, articleToken:String? = nil, _ reply:@escaping(Any?,String?)->Void){
        stopAudio()
        if let token = articleToken { articleAudio = ArticleAudio(token) }
        let text=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !text.isEmpty else {reply("{}",nil);return}
        guard natural,voice.isRunning else {systemVoice(text,kind);reply("{}",nil);return}
        requestedText=text
        requestedVoice=kind
        receivedPart=false
        audioReply=reply
        articleAudio?.generating=true
        sendVoice(["command":"read","id":speakID,"text":text,"voice":kind])
    }
    func alert(_ message:String){let a=NSAlert();a.messageText=message;a.runModal()}
    func webView(_ w:WKWebView,decidePolicyFor n:WKNavigationAction,decisionHandler done:@escaping (WKNavigationActionPolicy)->Void){
        if let url=n.request.url {
            if url.isFileURL && url.lastPathComponent=="index.html"{done(.allow);return}
            if n.navigationType == .linkActivated && url.scheme=="https" {NSWorkspace.shared.open(url)}
        }
        done(.cancel)
    }
    // The web view only receives files explicitly chosen in this sheet.
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        guard frame.isMainFrame else { completionHandler(nil); return }
        let picker = NSOpenPanel()
        picker.canChooseDirectories = false
        picker.canChooseFiles = true
        picker.allowsMultipleSelection = false
        picker.beginSheetModal(for: window) { result in
            completionHandler(result == .OK ? picker.urls : nil)
        }
    }
    func userContentController(_ c:WKUserContentController,didReceive m:WKScriptMessage,replyHandler reply:@escaping(Any?,String?)->Void){
        guard m.frameInfo.isMainFrame, let x=m.body as? [String:Any],var line=try? JSONSerialization.data(withJSONObject:x) else {reply(nil,"Invalid request");return}
        if x["action"] as? String=="voiceControl" {voiceRequest(x,reply:reply);return}
        if x["action"] as? String=="copy",let t=x["text"] as? String {
            NSPasteboard.general.clearContents()
            if NSPasteboard.general.setString(t, forType:.string){ reply("{}",nil) } else {reply(nil,"Copy failed. Select the prompt and copy it manually.")}
            return
        }
        if x["action"] as? String == "articleAudio", let cmd = x["command"] as? String,
           let token = x["token"] as? String {
            if cmd == "start", let text = x["text"] as? String, !text.isEmpty {
                speak(text, x["voice"] as? String == "male" ? "male" : "female", articleToken:token) { _,_ in }
            }
            let result = articleControl(cmd, token:token)
            guard let json = try? JSONSerialization.data(withJSONObject:["ok":result]) else {
                reply(nil,"Cannot read audio position.")
                return
            }
            reply(String(decoding:json,as:UTF8.self),nil)
            return
        }
        if x["action"] as? String=="speak",let t=x["text"] as? String{
            speak(t,(x["voice"] as? String)=="male" ? "male":"female",reply);return
        }
        line.append(10)
        let query=line
        queue.async{[self] in
            do{
                guard child.isRunning else{throw CocoaError(.fileReadUnknown)}
                try input.fileHandleForWriting.write(contentsOf:query)
                // Scan each byte once, even when the initial catalog arrives in many chunks.
                var scanFrom=buffer.startIndex
                let i:Data.Index
                while true {
                    if let end=buffer[scanFrom...].firstIndex(of:10) {
                        i=end
                        break
                    }
                    let piece=output.fileHandleForReading.availableData
                    if piece.isEmpty {throw CocoaError(.fileReadUnknown)}
                    scanFrom=buffer.endIndex
                    buffer.append(piece)
                }
                let result=String(decoding:buffer[..<i],as:UTF8.self)
                buffer.removeSubrange(...i)
                DispatchQueue.main.async{reply(result,nil)}
            }catch{
                DispatchQueue.main.async{reply(nil,"Could not start the study service. Reopen English Practice.")}
            }
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{return true}
    func applicationWillTerminate(_ notification:Notification){
        input.fileHandleForWriting.closeFile()
        voiceIn.fileHandleForWriting.closeFile()
    }
}
let delegate=App()
NSApplication.shared.setActivationPolicy(.regular)
NSApplication.shared.delegate=delegate
NSApplication.shared.run()
