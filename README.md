# StreamHist

A streaming histogram in Swift. It summarizes a stream of numbers in a small set of bins, 48 by default, and adds more when the range gets wide. A phone can use it to estimate a distribution without storing the values. We wrote it at Set in January 2017 for learning when and how long someone is at a place.

## Example

```swift
import StreamHist

let hist = StreamHist(maxBins: 48, isWeighted: false, locationId: "home")
hist.update([1, 2, 2, 3, 8])
hist.pdf(2)
```

## Building it

The code is Swift 3 for iOS 10, with RealmSwift from CocoaPods. I haven't built it with a current Xcode. It is not maintained.

## Credits

It's a port of Carson Farmer's Python [streamhist](https://github.com/carsonfarmer/streamhist), which builds on [gohistogram](https://github.com/VividCortex/gohistogram) and [BigML's histogram](https://github.com/bigmlcom/histogram). Aaron Sutula and Sander Pick also worked on this version.

MIT license. The parts adapted from BigML are under Apache 2.0.
