//
//  DisplayLinkDriver.swift
//  prpht
//
//  CADisplayLink wrapper for the crash game's tick loop.
//
//  The multiplier has to be authoritative — the round busts on the model's
//  clock, not on whatever frame a view happened to draw — so the loop lives in
//  the view model and the view reads the published value. That rules out
//  deriving the multiplier inside a TimelineView, which would leave the crash
//  check dependent on redraws.
//

import QuartzCore

@MainActor
final class DisplayLinkDriver {
    private var link: CADisplayLink?
    private var proxy: Proxy?
    private var startedAt: CFTimeInterval = 0

    var isRunning: Bool { link != nil }

    /// `tick` receives seconds elapsed since `start` was called.
    func start(_ tick: @escaping (CFTimeInterval) -> Void) {
        stop()
        let proxy = Proxy { [weak self] link in
            guard let self else { return }
            if self.startedAt == 0 { self.startedAt = link.timestamp }
            tick(link.timestamp - self.startedAt)
        }
        let link = CADisplayLink(target: proxy, selector: #selector(Proxy.handle(_:)))
        // ProMotion would otherwise run this at 120Hz. The curve is a slowly
        // growing line and the bust is checked against a number the server
        // fixed before the first frame, so the extra sixty ticks a second buy
        // nothing but heat.
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        // .common so the loop survives a scroll or a sheet drag elsewhere.
        link.add(to: .main, forMode: .common)
        self.proxy = proxy
        self.link = link
        self.startedAt = 0
    }

    func stop() {
        link?.invalidate()
        link = nil
        proxy = nil
        startedAt = 0
    }

    deinit {
        // `link` retains the proxy, not self; invalidating here is safe from
        // any thread the object happens to be released on.
        link?.invalidate()
    }

    /// CADisplayLink demands an @objc target and retains it, so the closure
    /// hangs off a separate object rather than the driver itself.
    private final class Proxy: NSObject {
        private let body: (CADisplayLink) -> Void
        init(_ body: @escaping (CADisplayLink) -> Void) { self.body = body }
        @objc func handle(_ link: CADisplayLink) { body(link) }
    }
}
