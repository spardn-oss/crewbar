# Taps, holds and swipes on the Touch Bar

Read this before adding any control that does more than a plain tap. Each rule below
cost a broken release or several rounds of guessing.

## 1. Hold timers must run while the finger is down

A `Timer.scheduledTimer` runs only in the default run-loop mode. While a finger is on
the Touch Bar, AppKit runs the loop in an event-tracking mode, so that timer waits until
the finger lifts. A 0.5 s "hold" then fires only after release, and the hold acts like a tap.

Use the helper in `CrewButton.swift` for any timer that must fire during a touch (holds,
long-presses, auto-repeat, flick spin):

```swift
holdTimer = Timer.duringTouches(0.5, repeats: false) { _ in /* hold fired */ }
```

It adds the timer to `RunLoop.main` in `.common` modes.

## 2. Only left/right is real

Apple: Touch Bar touches "have only a meaningful x, or horizontal, component". You can't
detect swipes up or down. Use a hold, or a separate button, to switch modes (the seek dial
switches wheel ↔ push-to-speed with a hold).

## 3. A view can get touches or mouse events

Most views with `allowedTouchTypes = [.direct]` get `touchesBegan / Moved / Ended`.
Some paths deliver the same finger as `mouseDown / mouseDragged / mouseUp`. Handle both
with the same code (`CrewButton`, `SeekDial`):

```swift
override func touchesBegan(with e: NSEvent) { begin(e.touches(matching: .began, in: self).first?.location(in: self).x ?? 0) }
override func mouseDown(with e: NSEvent)    { begin(convert(e.locationInWindow, from: nil).x) }
```

## 4. Multi-finger swipes must not press buttons

The bar's 2- and 3-finger swipes (volume, brightness) are `NSPanGestureRecognizer`s
on the row's host view. AppKit has no `cancelsTouchesInView`, so the buttons under the
fingers still get their own `touchesEnded`. Every tap handler checks the shared gate:

```swift
override func touchesBegan(with e: NSEvent) { TouchGate.saw(e); … }
override func touchesEnded(with e: NSEvent) { guard !TouchGate.blocked(e) else { return }; tap() }
```

`TouchGate` (in `CrewButton.swift`) remembers a second finger or a running swipe for a
moment. Don't block a tap only because some finger is still marked "touching". A
single stuck touch would then block every tap on the bar.

## 5. Debug on the real bar with a file, not the system log

`log show` may return nothing on a locked-down Mac. When a gesture misbehaves, write a
few lines with timings to a temporary file (for example `~/.crewbar/touch.log`): began,
moved, ended, timer fired. Have one real touch tried on the bar, read the file, and fix
the cause. Remove the logging afterwards.

## Checklist for a new control

- Timers that fire during a touch use `Timer.duringTouches`.
- It works from both touch events and mouse events.
- Its tap handler respects `TouchGate`.
- It uses no vertical gestures.
- You tried it on a real Touch Bar, not only in an offscreen render.
