import SwiftUI
import UIKit
import AVFoundation

/// Experimental native wrapper; production wiring and compatibility validation remain separate.
struct DirectorGameView: UIViewControllerRepresentable {
    let edition: DirectorEdition
    func makeUIViewController(context: Context) -> DirectorGameController { DirectorGameController(edition: edition) }
    func updateUIViewController(_ controller: DirectorGameController, context: Context) {}
    static func dismantleUIViewController(_ controller: DirectorGameController, coordinator: ()) { controller.closeHost() }
}

private final class DirectorSurface: UIImageView {
    var handle: ((UITouch.Phase, Int32, Int32) -> Void)?
    private var active = false
    private var lastPosition: (Int32, Int32)?
    override init(frame: CGRect) { super.init(frame: frame); contentMode = .scaleToFill; isUserInteractionEnabled = true; isMultipleTouchEnabled = false }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    private func position(_ touch: UITouch, clamp: Bool) -> (Int32, Int32)? {
        let frame = bounds
        guard frame.width > 0, frame.height > 0 else { return nil }
        let p = touch.location(in: self)
        guard clamp || frame.contains(p) else { return nil }
        let x = min(623, max(0, Int((p.x - frame.minX) * 624 / frame.width)))
        let y = min(349, max(0, Int((p.y - frame.minY) * 350 / frame.height)))
        return (Int32(x), Int32(y))
    }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { guard !active, let t=touches.first, let (x,y)=position(t,clamp:false) else{return};active=true;lastPosition=(x,y);handle?(.began,x,y) }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { guard active,let t=touches.first,let (x,y)=position(t,clamp:true) else{return};lastPosition=(x,y);handle?(.moved,x,y) }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { guard active else{return};if let t=touches.first,let point=position(t,clamp:true){lastPosition=point};endActiveTouch() }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { guard active else{return};if let t=touches.first,let point=position(t,clamp:true){lastPosition=point};endActiveTouch() }
    func endActiveTouch() { guard active else{return};active=false;if let (x,y)=lastPosition {handle?(.ended,x,y)};lastPosition=nil }
}

final class DirectorGameController: UIViewController {
    private let edition: DirectorEdition
    private let core = DirectorCore()
    private let worker = DispatchQueue(label: "com.wireproof.minigolf.director")
    private let image = DirectorSurface(frame: .zero)
    private let message = UILabel()
    private var timer: Timer?
    private var busy = false, loaded = false, closed = false, inactive = false
    private var nextTickTime: TimeInterval = 0
    private var observers: [NSObjectProtocol] = []
    init(edition: DirectorEdition) { self.edition=edition;super.init(nibName:nil,bundle:nil) }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    override func viewDidLoad() {
        super.viewDidLoad();view.backgroundColor = .clear
        image.isAccessibilityElement=true;image.accessibilityIdentifier="director-stage";image.translatesAutoresizingMaskIntoConstraints=false;view.addSubview(image)
        message.textColor = .white;message.font = .preferredFont(forTextStyle:.footnote);message.numberOfLines=0;message.textAlignment = .center;message.text="Loading…";message.translatesAutoresizingMaskIntoConstraints=false;view.addSubview(message)
        NSLayoutConstraint.activate([image.leadingAnchor.constraint(equalTo:view.leadingAnchor),image.trailingAnchor.constraint(equalTo:view.trailingAnchor),image.topAnchor.constraint(equalTo:view.topAnchor),image.bottomAnchor.constraint(equalTo:view.bottomAnchor),message.centerXAnchor.constraint(equalTo:view.centerXAnchor),message.topAnchor.constraint(equalTo:view.safeAreaLayoutGuide.topAnchor,constant:8),message.widthAnchor.constraint(lessThanOrEqualTo:view.safeAreaLayoutGuide.widthAnchor,constant:-16)])
        image.handle = { [weak self] phase,x,y in guard let self, !self.closed, self.loaded, !self.inactive else{return};let core=self.core;self.worker.async { switch phase { case .began: core.mouseMoveX(x,y:y);core.mouseDownX(x,y:y);case .moved:core.mouseMoveX(x,y:y);case .ended,.cancelled:core.mouseUpX(x,y:y);default:break } } }
        let nc=NotificationCenter.default
        observers.append(nc.addObserver(forName:UIApplication.willResignActiveNotification,object:nil,queue:.main){[weak self] _ in self?.suspendHost()})
        observers.append(nc.addObserver(forName:UIApplication.didBecomeActiveNotification,object:nil,queue:.main){[weak self] _ in self?.resumeHost()})
        guard let paths=edition.paths() else { message.text="Game files are unavailable.";return }
        do { try AVAudioSession.sharedInstance().setCategory(.ambient);try AVAudioSession.sharedInstance().setActive(true) } catch { NSLog("Director audio session: %@",error.localizedDescription) }
        let core=self.core, key=edition.key
        worker.async { [weak self] in
            do { try core.loadMovie(paths.movie,cast:paths.cast,key:key);DispatchQueue.main.async { guard let self,!self.closed else {return};self.loaded=true;self.message.isHidden=true;if self.inactive { self.worker.async {core.pause()} } else { self.startTimer() } } }
            catch { DispatchQueue.main.async { [weak self] in guard let self,!self.closed else{return};self.message.text="Couldn’t load \(self.edition.title): \(error.localizedDescription)" } }
        }
    }
    private func startTimer(){guard timer == nil,loaded,!closed,!inactive else{return};nextTickTime=ProcessInfo.processInfo.systemUptime;timer=Timer.scheduledTimer(withTimeInterval:1.0/30.0,repeats:true){[weak self] _ in self?.advance()} }
    private func advance(){
        guard !busy,!closed,!inactive else{return}
        let now=ProcessInfo.processInfo.systemUptime
        guard now>=nextTickTime else{return}
        // Bounded catch-up; never enqueue an unbounded backlog when the app stalls.
        let count=min(4, 1+Int((now-nextTickTime)*30))
        nextTickTime += Double(count)/30
        if now-nextTickTime > 0.5 { nextTickTime=now }
        busy=true;let core=self.core
        worker.async { [weak self] in
            var frame: UIImage?
            for index in 0..<count { frame=core.tickAndRender(index==count-1) }
#if DEBUG
            let telemetry=core.testTelemetry
#endif
            DispatchQueue.main.async { guard let self else{return};self.busy=false;if !self.closed {if let frame {self.image.image=frame}
#if DEBUG
                self.image.accessibilityValue=telemetry
#endif
            } }
        }
    }
    private func suspendHost(){guard !closed,!inactive else{return};image.endActiveTouch();inactive=true;timer?.invalidate();timer=nil;let core=self.core;worker.async{core.pause()} }
    private func resumeHost(){guard !closed,inactive else{return};inactive=false;let core=self.core;worker.async{core.resume()};startTimer() }
    func closeHost(){guard !closed else{return};closed=true;timer?.invalidate();timer=nil;image.handle=nil;for token in observers {NotificationCenter.default.removeObserver(token)};observers.removeAll();let core=self.core;worker.async{core.close()} }
    deinit { for token in observers { NotificationCenter.default.removeObserver(token) } }
}
