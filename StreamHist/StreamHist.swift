//
//  StreamHist.swift
//  StreamHist
//
//  Created by Andrew Hill on 1/13/17.
//  Copyright © 2017 Set. All rights reserved.
//

import Foundation
import RealmSwift

/*
 Original text from Python library
 
 A streaming approximate histogram based on the algorithms found in Ben-Haim &
 Tom-Tov's Streaming Parallel Decision Tree Algorithm [1]_. Histogram bins do
 not have a preset size. As values stream into the histogram, bins are
 dynamically added && merged.
 
 The accurate method of calculating quantiles (like percentiles) requires data
 to be sorted. Streaming histograms make it possible to approximate quantiles
 without sorting (or even individually storing) values.
 
 A maximum bin size is passed as an argument to the init methods. A larger bin
 size yields more accurate approximations at the cost of increased memory
 utilization && performance. There is no "optimal" bin count, but somewhere
 between 20 && 80 bins should be sufficient.
 
 The historgram class implented here is based on VividCortex's "Streaming
 approximate histograms in Go" [2]_, which is released under the MIT Open
 Source license. Additional algorithmic adjustments && methods were adapted from
 BigLM's "Streaming Histograms for Clojure/Java" [3]_, which is released under
 the Apache License, Version 2.0.
 
 References
 ----------
 .. [1] http://jmlr.org/papers/volume11/ben-haim10a/ben-haim10a.pdf
 .. [2] https://github.com/VividCortex/gohistogram
 .. [3] https://github.com/bigmlcom/histogram
 .. [4] https://vividcortex.com/blog/2013/07/08/streaming-approximate-histograms/
 
 
 # Copyright © 2015 Carson Farmer <carsonfarmer@gmail.com>
 # Copyright © 2013 VividCortex
 # All rights reserved. MIT Licensed.
 # Copyright © 2013, 2014, 2015 BigML
 # Licensed under the Apache License, Version 2.0
 
 */

public class StreamHist: Object {
  /* A StreamHist implementation. */

  dynamic public var locationId: String = ""
  public var bins = List<Bin>()

  // Bandaid. Lets the StreamHist object queue Bins for deletion by realm
  public var deletes = List<Bin>()

  dynamic public var avgBinWidth: Int = 60*300 // every 60 minutes for a hist that spans entire day
  dynamic public var maxBins: Int = 48 // every 30 minutes for a hist that spans entire day
  dynamic public var freeze: Int = -1
  dynamic public var isWeighted: Bool = false
  dynamic public var min: Double = DBL_MAX
  dynamic public var max: Double = DBL_MIN
  dynamic public var total: Int = 0
  dynamic public var missingCount: Int = 0

  /*Exponentially weighted streaming histogram.
   WeightedHist implements bin values as exponentially-weighted moving
   averages. This allows the histogram to be used for long periods of time
   with many values without worrying too much about overflows. Moving
   averages also give more recent values more weight (via the alpha
   parameter), which in turn means we can approximate quantiles with recency
   factored in.
   */
  dynamic public var isExponential: Bool = true
  dynamic public var alpha: Double = 2/31

  convenience public init (maxBins: Int, isWeighted: Bool, locationId: String) {
    /*Create a Histogram with a max of n bins. */
    self.init()
    self.maxBins = maxBins
    self.isWeighted = isWeighted
    self.locationId = locationId
  }

  public func scaleDown(exclude: Int) {
    // used if is_exponential
    // Not a very optimal way to implement this...
    for (i, b) in self.bins.enumerated() {
      if i != exclude {
        b.count = ewma(old: b.count, new: 0, alpha: self.alpha)
      }
    }
  }

  public func update(_ points: [Double], count: Int = 1) {
    for point in points {
      self.update(point: point, count: count)
    }
  }

  public func update(point: Double, count: Int = 1) {
    /*Add a point to the histogram.*/
    self.insert(point: point, count: count)
    self.trim()
  }

  public func insert(point: Double, count: Int = 1) {
    /*Inserts a point to the histogram.
     
     This method implements Steps 1-4 from Algorithm 1 (Update) in ref [1].
     
     Notes
     -----
     It is better to use `update` when inserting data into the histogram,
     as `insert` does not automatically update the total point count, or
     call `trim` after the insertion. For large batches of inserts, insert
     may be more efficient, but you are responsible for updating counts
     && trimming the bins 'manually'.
     
     Examples
     --------
     >>> # Using insert
     >>> h = StreamHist().insert(1).insert(2).insert(3)
     >>> h.update_total(3)
     >>> h.trim()
     
     >>> # Using update
     >>> h = StreamHist().update([1, 2, 3])
     */

    if self.isExponential {
      self.updateTotal(count)
    } else {
      self.updateTotal()
    }

    if self.min == DBL_MAX || self.min > point {
      self.min = point
    }

    if self.max == DBL_MIN || self.max < point {
      self.max = point
    }

    if let idx = self.bins.index(where: { $0.value == point }) {
      self.bins[idx].count += count
    } else {
      let bin = Bin(value: point, count: count, histId: self.locationId)
      if self.freeze > -1 && self.total >= self.freeze {
        let idx = self.bisect(value: point)
        var nextDist = DBL_MAX
        var prevDist = DBL_MAX
        if idx > 0 {
          prevDist = point - self.bins[idx-1].value
        }
        if idx > 0 && idx < self.bins.count {
          nextDist = self.bins[idx].value - point
        }
        if prevDist < nextDist {
          self.bins[idx-1].count += count
        } else {
          self.bins[idx].count += count
        }
      } else {
        self.sortedInsert(bin)
      }
    }
  }

  public func cdf(_ inputX: Double) -> Double {
    /*Return the value of the cumulative distribution function at x.*/
    return self.sum(inputX) / Double(self.total)
  }

  public func pdf(_ inputX: Double) -> Double {
    /*Return the value of the probability density function at x.*/
    return self.density(inputX) / Double(self.total)
  }

  public func gpdf(inputG: Double, inputX: Double) -> Double {
    /*Return a global probability density function at at: with global g.*/
    return self.density(inputX) * Double(self.total) / inputG
  }

  public func bounds() -> (Double?, Double?) {
    /*Return the upper (max( && lower (min) bounds of the distribution.*/
    if self.count > 0 {
      return (self.min, self.max)
    }
    return (nil, nil)
  }

  public var count: Int {
    /*Return the number of bins in this histogram.*/
    return self.total
  }
  public var median: Double? {
    /*Return a median for the points inserted into the histogram.
     
     This will be the true median whenever the histogram has less than
     the maximum number of bins, otherwise it will be an approximation.
     */
    if self.total == 0 {
      return nil
    }
    if self.bins.count >= self.maxBins {
      // Return the approximate median
      return self.quantiles(0.5)
    } else {
      // Return the 'exact' median when possible
      let mid = (self.total)/2
      if self.total % 2 == 0 {
        return (self.bins[mid-1] + self.bins[mid]).value
      }
      return self.bins[mid].value
    }
  }

  public var mean: Double? {
    /*Return the sample mean of the distribution.*/
    if self.total == 0 {
      return nil
    }
    var s = 0.0  // Sum
    for b in self.bins {
      s += b.value * Double(b.count)
    }
    return s / Double(self.total)
  }

  public var variance: Double? {
    /* Return the variance of the distribution. */
    if self.total < 2 {
      return nil
    }
    var s = 0.0
    for b in self.bins {
      s += Double(b.count) * pow((b.value - self.mean!), 2.0 )
    }
    return s / Double(self.total)
  }

  public func trim() {
    /*Merge adjacent bins to decrease bin count to the maximum value.
     
     This method implements Steps 5-6 from Algorithm 1 (Update) in ref [1].
     */
    while self.bins.count > self.maxBins {
      let diffs = binDiff(isWeighted: self.isWeighted)
      let min_d = diffs.min()
      let idx = diffs.index(where: {$0 == min_d})
      let value = self.bins[idx!].value
      let count = self.bins[idx!].count
      self.deletes.append(self.bins[idx!])
      self.bins.remove(at: idx!)
      self.bins[idx!].merge(value: value, count: count)
      self.resort(atIndex: idx!)
      self.growMaxBins() // ensure we don't drop useful data
    }
  }

  public func growMaxBins() {
    /*
     this funciton allows our # bins to grow as we receive more data
     so histograms remain informative even with relatively no data, e.g. init maxbins
     but as we get more data, the bin count goes up
     */
    let newBins = Int((self.max - self.min) / Double(self.avgBinWidth))
    if self.maxBins < newBins {
      self.maxBins = newBins
    }
  }

  public func updateTotal(_ size: Int = 1) {
    /*Update the internally-stored total number of points.*/
    self.total += size
  }

  public func updateTotal() {
    // Not a very optimal way to implement this...
    var total = 0
    for b in self.bins {
      total += b.count
    }
    self.total = total
  }

  public func sum(_ end: Double) -> Double {
    /* Return the estimated number of points in the interval [−∞, b].*/
    var ss = 0.0
    if end >= self.max {
      ss = Double(self.total)
    } else if end == self.bins.last?.value {
      // Shortcut for when i == max bin (see Steps 3-6)
      let last = self.bins.last
      ss = Double(self.total) - (Double((last?.count)!) / 2.0)
    } else if end >= self.min {

      var binIC = 0
      var binIV = self.min
      if let binI = self.floor(end) {
        binIC = binI.count
        binIV = binI.value
      }

      var binI1C = 0
      var binI1V = self.max
      if let binI1 = self.higher(end) {
        binI1C = binI1.count
        binI1V = binI1.value
      }

      var prevSum = Double(self.bins[0].count) / 2.0
      if binIV != self.min {
        let temp = binSums(less: end)
        if temp.count > 0 {
          prevSum = temp.reduce(0, +)
        } else {
          prevSum = 0.0
        }
      }
      ss = computeSum(inputX: end, binIC: binIC, binIV: binIV, binI1C: binI1C, binI1V: binI1V, prevSum: prevSum)
    }
    return ss
  }

  public func density(_ point: Double) -> Double {
    var dd = 0.0
    if point < self.min || point > self.max {
      dd = 0.0
    } else if point == self.min && point == self.max {
      dd = DBL_MAX
    } else if let _ = self.bins.index(where: { $0.value == point }) {
      let high = point.nextUp // next_after(p, DBL_MAX)
      let low = point.nextDown  //next_after(p, DBL_MIN)
      dd = (self.density(low) + self.density(high)) / 2.0
    } else {
      var binIC = 0
      var binIV = self.min
      if let binI = self.lower(point) {
        binIC = binI.count
        binIV = binI.value
      }
      var binI1C = 0
      var binI1V = self.max
      if let binI1 = self.higher(point) {
        binI1C = binI1.count
        binI1V = binI1.value
      }
      dd = computeDensity(point: point, binIC: binIC, binIV: binIV, binI1C: binI1C, binI1V: binI1V)
    }
    return dd
  }

  public func quantiles(quants: [Double]) -> [Double] {
    var result: [Double] = []
    for x in quants {
      result.append(self.quantiles(x))
    }
    return result
  }

  public func quantiles(_ quantile: Double) -> Double {
    // modified this to be the single quantile variant
    /*
     Return the estimated data value for the given quantile(s).
     
     The requested quantile(s) must be between 0 && 1. Note that even if a
     single quantile is input, a list is always returned.
     */
    let temp = binSums(less: nil)
    //    var sums = list(accumulate(temp))
    var sum = 0.0
    let sums = temp.map { (sum += $0, sum).1 }

    let targetSum = quantile * Double(self.total)

    if quantile <= 0 {
      return self.min
    } else if quantile >= Double(self.total) {
      return self.max
    } else {
      //      let idx = sums.bisect_left(target_sum)
      let idx = sums.index(where: { $0 >= targetSum })!
      let binI = self.bins[idx]
      var idx2 = idx
      if idx < sums.count {
        idx2 += 1
      }
      let binI1 = self.bins[idx2]

      var prevSum = 0.0
      if idx > 0 {
        prevSum = sums[idx-1]
      }
      return computeQuantile(inputX: targetSum,
                             binIC: binI.count,
                             binIV: binI.value,
                             binI1C: binI1.count,
                             binI1V: binI1.value,
                             prevSum: prevSum + 1)
    }
  }

  public func floor(_ value: Double) -> Bin? {
    var idx = -1
    if let _ = self.bins.index(where: { $0.value == value }) {
      idx = self.bisectLeft(value: value)
    } else {
      idx = self.bisectLeft(value: value) - 1
    }

    if idx >= 0 {
      return self.bins[idx]
    }
    return nil
  }

  public func ceiling(_ value: Double) -> Bin? {
    var idx = self.bisectRight(value: value)
    if let _ = self.bins.index(where: { $0.value == value }) {
      idx = idx - 1
    }
    if idx < self.bins.count {
      return self.bins[idx]
    }
    return nil
  }

  public func lower(_ value: Double ) -> Bin? {
    let idx = self.bisectLeft(value: value) - 1
    if idx >= 0 {
      return self.bins[idx]
    }
    return nil
  }

  func higher(_ value: Double ) -> Bin? {
    let idx = self.bisectRight(value: value)
    if idx < self.bins.count {
      return self.bins[idx]
    }
    return nil
  }

  public func computeBreaks(num: Int = 50) -> [Double] {
    /*Return output like that of numpy.histogram.*/
    var last = 0.0
    var counts: [Double] = []
    let lBounds = self.bounds()
    var bounds = linspace(start: lBounds.0!, stop: lBounds.1!, num: num)
    for e in bounds[1..<bounds.count] {
      let new = self.sum(e)
      counts.append(new-last)
      last = new
    }
    return counts
  }

  public func merge(_ other: StreamHist, size: Int? = nil) {
    // Merge another StreamHist object into this one.
    // This method implements Algorithm 2 (Merge) in ref [1].

    if other.total == 0 {   // Probably using sum here...
      return
    }
    for bin in other.bins {
      bin.histId = self.locationId
      self.sortedInsert(bin)
    }
    self.total += other.total

    if let size = size {
      self.maxBins = size
    }

    if self.min == DBL_MAX && other.min != DBL_MAX {
      self.min = other.min
    } else if other.min != DBL_MAX {
      self.min = Double(Swift.min(self.min, other.min))
    }
    if self.max == DBL_MIN && other.max != DBL_MIN {
      self.max = other.max
    } else if other.max != DBL_MIN {
      self.max = Double(Swift.max(self.max, other.max))
    }
    self.trim()
  }

  public func computeDensity(point: Double,
                             binIC: Int,
                             binIV: Double,
                             binI1C: Int,
                             binI1V: Double) -> Double {
    /*Finding the density starting from the sum.
     
     s = p + (1/2 + r - r^2/2)*i + r^2/2*i1
     r = (x - m) / (m1 - m)
     s_dx = i - (i1 - i) * (x - m) / (m1 - m)
     */
    let bDiff = point - binIV
    let pDiff = binI1V - binIV
    //  if p_diff == 0 {
    //    return 0.0
    //  }
    let bpRatio = bDiff / pDiff

    let inner = Double(binI1C - binIC) * bpRatio
    return (Double(binIC) + inner) * (1.0 / pDiff)
  }

  public func computeQuantile(inputX: Double,
                              binIC: Int,
                              binIV: Double,
                              binI1C: Int,
                              binI1V: Double,
                              prevSum: Double) -> Double {
    let d = inputX - prevSum
    let a = binI1C - binIC
    var u = -1.0
    if a == 0 {
      let offset = d / (Double(binIC + binI1C) / 2.0)
      u = binIV + (offset * (binI1V - binIV))
    } else {
      let b = 2.0 * Double(binIC)
      let c = -2.0 * d
      let z = findZ(compA: Double(a), compB: b, compC: c)
      u = (binIV + (binI1V - binIV) * z!)
    }
    return u
  }

  public func computeSum(inputX: Double,
                         binIC: Int,
                         binIV: Double,
                         binI1C: Int,
                         binI1V: Double,
                         prevSum: Double) -> Double {
    let bDiff = inputX - binIV
    let pDiff = binI1V - binIV
    let bpRatio = bDiff / pDiff

    let i1Term = 0.5 * pow(bpRatio, 2.0)
    let iTerm = bpRatio - i1Term

    let first = prevSum + Double(binIC) * iTerm
    let ss = first + Double(binI1C) * i1Term

    return ss
  }

  public func binSums(less: Double?) -> [Double] {
    let binCount = self.bins.count
    var results: [Double] = []
    for i in 0..<binCount {
      let binA = self.bins[i]
      if i + 1 < self.bins.count {
        let binB = self.bins[i+1]
        if less == nil || binB.value <= less! {
          results.append((Double(binA.count) + Double(binB.count))/2)
        }
      }
    }
    return results
  }

  public func binDiff(isWeighted: Bool = false) -> [Double] {
    let binCount = self.bins.count
    var results: [Double] = []
    for i in 0..<binCount {
      let binA = self.bins[i]
      if i + 1 < self.bins.count {
        let binB = self.bins[i + 1]
        results.append(diff(binA: binA, binB: binB, isWeighted: isWeighted))
      }
    }
    return results
  }

  public func diff(binA: Bin, binB: Bin, isWeighted: Bool) -> Double {
    let _E = 2.718281828459045 // should replace with swift builtin
    var diff = binB.value - binA.value
    if isWeighted {
      diff *= log(_E + Swift.min(Double(binA.count), Double(binB.count)))
    }
    return diff
  }

  public func bisect(value: Double) -> Int {
    if let result = self.bins.index(where: {$0.value >= value}) {
      return result
    } else {
      return self.bins.count
    }
  }

  public func bisectLeft(value: Double) -> Int {
    if let result = self.bins.index(where: {$0.value >= value}) {
      return result
    }
    return self.bins.count
  }

  public func bisectRight(value: Double) -> Int {
    if let result = self.bins.index(where: {$0.value > value}) {
      return result
    }
    return self.bins.count
  }

  public func sortedInsert (_ new: Bin) {
    if self.bins.count < 1 {
      self.bins.append(new)
    } else {
      var y = 0
      while y < self.bins.count && self.bins[y].value < new.value {
        y += 1
      }
      self.bins.insert(new, at: y)
    }
  }

  public func resort(atIndex index: Int) {
    guard self.bins.count > 1 else { return } // nothing to sort
    guard index < self.bins.count - 1 else { return } // it's already max
    var nextIndex = index + 1
    var update = false
    while nextIndex < self.bins.count
      && self.bins[nextIndex].value
      < self.bins[index].value {
      nextIndex += 1
      update = true
    }
    if update {
      // the old binswitcheroo
      let element = self.bins.remove(at: index)
      self.bins.insert(element, at: nextIndex - 1)
    }
  }

  func report() -> String {
    /*Return a string reprentation of the histogram.*/
    let fingerprint = "\(self.bins.count)-\(self.missingCount)-\(self.total)-\(self.mean)-\(self.density)"
    if self.bins.count > 0 {
      print("Mean\tCount\n----\t-----\n")
      for bin in self.bins {
        print("bin: ", bin.value, bin.count)
      }
      print("Missing values:", self.missingCount)
      print("Total count:", self.total)
    }
    print( "Empty histogram")
    return fingerprint
  }
}
