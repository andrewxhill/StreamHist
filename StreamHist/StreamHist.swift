import Foundation
import RxSwift
import RxCocoa

/// An object representing a change to a set of SetPlaces
public class SetBinsUpdate {
  /// Set of added places
  public var added: Set<SetBin>
  /// Set of changed places
  public var changed: Set<SetBin>
  /// Set of removed places
  public var removed: Set<SetBin>
  /**
   Initializes a new update.
   
   - Returns: An empty update.
   */
  public init() {
    self.added = []
    self.changed = []
    self.removed = []
  }
  /**
   Removes duplicates from the update.
   
   - Returns: The update.
   */
  public func distinct() -> SetBinsUpdate {
    changed.forEach { bin in
      if added.contains(bin) {
        changed.remove(bin)
      }
      if removed.contains(bin) {
        changed.remove(bin)
      }
    }
    return self
  }
}
/// A collection of agglomeratively added measurements along 1D
public class StreamHist {
  /// String identifier
  public var id: String
  /// Set collection of current bins
  public var bins = [SetBin]()
  /// allows for extents growth by targeting average width
  public var averageWidth: Int = 60*300
  /// creates the maximum allowable bins, autoscales with more information
  public var kmax: Int = 48
  /// tracks the maximum known extent
  public var domainMin: Double = DBL_MAX
  /// creates the minimum known extent
  public var domainMax: Double = DBL_MIN
  /// count of the total added records
  public var total: Int = 0
  /// freeze
  public var freeze: Int = -1
  public var weighted: Bool = false
  public var missing: Int = 0
  /// Boolean exponentially weighted streaming histogram.
  public var isExponential: Bool = true
  public var alpha: Double = 2/31
  /// Subject used to publish updates to the set of places
  private var publish: PublishSubject<SetBinsUpdate>!
  /// Observable describing all changes to places set
  public var updates: Observable<SetBinsUpdate>!
  /**
   Initializes a new collection of bins.
   
   - Parameters:
   - kmax: total number of initial bins to build
   - weighted: boolean exponentially weighted streaming histogram.
   - id: Optional identifier
   
   - Returns: A collection of bins.
   */
  public init (kmax: Int, weighted: Bool, id: String? = nil) {
    self.id = id ?? UUID().uuidString
    self.kmax = kmax
    self.weighted = weighted
    self.publish = PublishSubject()
    self.updates = self.publish.asObservable()
  }
  /**
   Adds count records at x
   
   - Parameters:
   - x: x axis value
   - count: number of records being added at x
   
   - Returns:
   */
  public func add(x: Double, count: Int = 1) {
    if self.isExponential {
      self.updateTotal(count)
    } else {
      self.update_total()
    }
    if self.domainMin == DBL_MAX || self.domainMin > x {
      self.domainMin = x
    }
    if self.domainMax == DBL_MIN || self.domainMax < x {
      self.domainMax = x
    }
    self.insert(x: x, count: count)
  }
  /**
   Inserts a new Bin at the proper index location
   
   - Parameters:
   - new: the Bin to insert
   
   - Returns: properly sorted array
   */
  public func sortedInsert ( _ new: SetBin) {
    if self.bins.count < 1 {
      self.bins.append(new)
    } else {
      var y = 0
      while y < self.bins.count && self.bins[y].center < new.center {
        y += 1
      }
      self.bins.insert(new, at: y)
    }
  }
  /**
   Inserts count records at x
   
   - Parameters:
   - x: x axis value
   - count: number of records being added at x
   
   - Returns:
   */
  private func insert(x: Double, count: Int = 1) {
    let update = SetBinsUpdate()
    if let idx = self.bins.index(where: {$0.center == x}) {
      self.bins[idx].count += count
      update.changed.insert(self.bins[idx])
    } else {
      let b = SetBin(center: x, count: count, parentId: self.id)
      if self.freeze > -1 && self.total >= self.freeze {
        let idx = self.bisect(value: x)
        var next_dist = DBL_MAX
        var prev_dist = DBL_MAX
        if idx > 0 {
          prev_dist = x - self.bins[idx-1].center
        }
        if idx > 0 && idx < self.bins.count {
          next_dist = self.bins[idx].center - x
          update.changed.insert(self.bins[idx])
        }
        if prev_dist < next_dist {
          self.bins[idx-1].count += count
          update.changed.insert(self.bins[idx-1])
        } else {
          self.bins[idx].count += count
          update.changed.insert(self.bins[idx])
        }
      } else {
        self.sortedInsert(b)
      }
      update.added.insert(b)
    }
    // in-line trim function
    while self.bins.count > self.kmax {
      let diffs = binDiff(weighted: self.weighted)
      let min_d = diffs.min()
      let idx = diffs.index(where: {$0 == min_d})
      let center = self.bins[idx!].center
      let count = self.bins[idx!].count
      update.removed.insert(self.bins[idx!])
      self.bins.remove(at: idx!)
      self.bins[idx!].merge(center: center, count: count)
      update.changed.insert(self.bins[idx!])
      self.resort(at: idx!)
      self.growKmax() // ensure we don't drop useful data
    }
    publish.onNext(update.distinct())
  }
  public func trim() {
    let update = SetBinsUpdate()
    while self.bins.count > self.kmax {
      let diffs = binDiff(weighted: self.weighted)
      let min_d = diffs.min()
      let idx = diffs.index(where: {$0 == min_d})
      let center = self.bins[idx!].center
      let count = self.bins[idx!].count
      update.removed.insert(self.bins[idx!])
      self.bins.remove(at: idx!)
      self.bins[idx!].merge(center: center, count: count)
      update.changed.insert(self.bins[idx!])
      self.resort(at: idx!)
      self.growKmax() // ensure we don't drop useful data
    }
    publish.onNext(update.distinct())
  }
  /**
   Sorts the array of bins by center
   
   - Parameters:
   - at: the index value of the array to start sorting at
   
   - Returns: properly sorted array
   */
  public func resort (at: Int) {
    guard self.bins.count > 1 else { return } // nothing to sort
    guard at < self.bins.count - 1 else { return } // it's already max
    var y = at + 1
    var update = false
    while y < self.bins.count && self.bins[y].center < self.bins[at].center {
      y += 1
      update = true
    }
    if update {
      // the old binswitcheroo
      let element = self.bins.remove(at: at)
      self.bins.insert(element, at: y - 1)
    }
  }
  // MARK: Public measurement methods
  /**
   Return the value of the cumulative distribution function at x
   
   - Parameters:
   - x: x axis value
   
   - Returns: a double
   */
  public func cdf(_ x: Double) -> Double {
    return self.sum(x) / Double(self.total)
  }
  /**
   Return the value of the probability distribution function at x
   
   - Parameters:
   - x: x axis value
   
   - Returns: a double
   */
  public func pdf(_ x: Double) -> Double {
    return self.density(x) / Double(self.total)
  }
  /**
   Return the value of the global probability distribution function at x
   
   - Parameters:
   - g: global probability at x
   - x: x axis value
   
   - Returns: a double
   */
  public func gpdf(g: Double, x: Double) -> Double {
    return self.density(x) * Double(self.total) / g
  }
  /// Return the number of records in this histogram
  public var count: Int {
    return self.total
  }
  /// Return a median for the points inserted into the histogram.
  public var median: Double? {
    if self.total == 0 {
      return nil
    }
    if self.bins.count >= self.kmax {
      // Return the approximate median
      return self.quantiles(0.5)
    } else {
      // Return the 'exact' median when possible
      let mid = (self.total)/2
      if self.total % 2 == 0 {
        return (self.bins[mid-1] + self.bins[mid]).center
      }
      return self.bins[mid].center
    }
  }
  /// Return the sample mean of the distribution.
  public var mean: Double? {
    if self.total == 0 {
      return nil
    }
    var s = 0.0  // Sum
    for b in self.bins {
      s += b.center * Double(b.count)
    }
    return s / Double(self.total)
  }
  /// Return the variance of the distribution.
  public var variance: Double? {
    if self.total < 2 {
      return nil
    }
    var s = 0.0
    for b in self.bins {
      s += Double(b.count) * pow((b.center - self.mean!), 2.0 )
    }
    return s / Double(self.total)
  }
  public func density(_ x: Double) -> Double {
    var dd = 0.0
    if x < self.domainMin || x > self.domainMax {
      dd = 0.0
    } else if x == self.domainMin && x == self.domainMax {
      dd = DBL_MAX
    } else if let _ = self.bins.index(where: {$0.center == x}) {
      let high = x.nextUp
      let low = x.nextDown
      dd = (self.density(low) + self.density(high)) / 2.0
    } else {
      var bin_iC = 0
      var bin_iV = self.domainMin
      if let bin_i = self.lower(x) {
        bin_iC = bin_i.count
        bin_iV = bin_i.center
      }
      var bin_i1C = 0
      var bin_i1V = self.domainMax
      if let bin_i1 = self.higher(x) {
        bin_i1C = bin_i1.count
        bin_i1V = bin_i1.center
      }
      dd = computeDensity(p: x, biniC: bin_iC, biniV: bin_iV, bini1C: bin_i1C, bini1V: bin_i1V)
    }
    return dd
  }
  /// Return the estimated number of points in the interval [−∞, b].
  public func sum(_ x: Double) -> Double {
    var ss = 0.0
    if x >= self.domainMax {
      ss = Double(self.total)
    } else if x == self.bins.last?.center {
      // Shortcut for when i == max bin (see Steps 3-6)
      let last = self.bins.last
      ss = Double(self.total) - (Double((last?.count)!) / 2.0)
    } else if x >= self.domainMin {
      var bin_iC = 0
      var bin_iV = self.domainMin
      if let bin_i = self.floor(x) {
        bin_iC = bin_i.count
        bin_iV = bin_i.center
      }
      var bin_i1C = 0
      var bin_i1V = self.domainMax
      if let bin_i1 = self.higher(x) {
        bin_i1C = bin_i1.count
        bin_i1V = bin_i1.center
      }
      var prevSum = Double(self.bins[0].count) / 2.0
      if bin_iV != self.domainMin {
        let temp = binSums(less: x)
        if temp.count > 0 {
          prevSum = temp.reduce(0, +)
        } else {
          prevSum = 0.0
        }
      }
      //      ss = _compute_sum(x: x, bin_i: bin_i!, bin_i1: bin_i1!, prev_sum: prev_sum)
      ss = computeSum(x: x, biniC: bin_iC, biniV: bin_iV, bini1C: bin_i1C, bini1V: bin_i1V, prevSum: prevSum)
    }
    return ss
  }
  /**
   Return the estimated data value for the given quantile(s).
   
   The requested quantile(s) must be between 0 && 1. Note that even if a
   single quantile is input, a list is always returned.
   */
  public func quantiles(_ q: Double) -> Double {
    let temp = binSums(less: nil)
    //    var sums = list(accumulate(temp))
    var sum = 0.0
    let sums = temp.map { (sum += $0, sum).1 }
    let target_sum = q * Double(self.total)
    if q <= 0 {
      return self.domainMin
    } else if q >= Double(self.total) {
      return self.domainMax
    } else {
      let idx = sums.index(where: {$0 >= target_sum})!
      let bin_i = self.bins[idx]
      var idx2 = idx
      if idx < sums.count {
        idx2 += 1
      }
      let bin_i1 = self.bins[idx2]
      var prevSum = 0.0
      if idx > 0 {
        prevSum = sums[idx-1]
      }
      return computeQuantile(
              x: target_sum, biniC: bin_i.count,
              biniV: bin_i.center, bini1C: bin_i1.count,
              bini1V: bin_i1.center, prevSum: prevSum+1)
    }
  }
  // MARK: StreamHist to StreamHist methods
  /**
   Scales down each bin's total count value
   
   - Parameters:
   - exclude: any bin index to skip
   
   - Returns: A new count for each bin
   */
  public func scaleDown(exclude: [Int]) {
    for (i, b) in self.bins.enumerated() {
      if exclude.contains(i) {
        b.count = ewma(old: b.count, new: 0, alpha: self.alpha)
      }
    }
  }
  // MARK: Private
  /// this funciton allows our # bins to grow as we receive more data
  /// so histograms remain informative even with relatively no data, e.g. init maxbins
  /// but as we get more data, the bin count goes up
  private func growKmax() {
    let newBins = Int((self.domainMax - self.domainMin) / Double(self.averageWidth))
    if self.kmax < newBins {
      self.kmax = newBins
    }
  }
  /// Update the internally-stored total number of points.
  private func updateTotal( _ count: Int = 1) {
    self.total += count
  }
  /// Recalculate the total from scratch
  private func update_total() {
    var total = 0
    for b in self.bins {
      total += b.count
    }
    self.total = total
  }
  private func floor(_ p: Double) -> SetBin? {
    var idx = -1
    if let _ = self.bins.index(where: {$0.center == p}) {
      idx = self.bisectLeft(value: p)
    } else {
      idx = self.bisectLeft(value: p) - 1
    }
    if idx >= 0 {
      return self.bins[idx]
    }
    return nil
  }
  private func ceiling(_ p: Double) -> SetBin? {
    var idx = self.bisectRight(value: p)
    if let _ = self.bins.index(where: {$0.center == p}) {
      idx = idx - 1
    }
    if idx < self.bins.count {
      return self.bins[idx]
    }
    return nil
  }
  private func lower(_ p: Double ) -> SetBin? {
    let idx = self.bisectLeft(value: p) - 1
    if idx >= 0 {
      return self.bins[idx]
    }
    return nil
  }
  private func higher(_ p: Double ) -> SetBin? {
    let idx = self.bisectRight(value: p)
    if idx < self.bins.count {
      return self.bins[idx]
    }
    return nil
  }
  /// Finding the density starting from the sum.
  private func computeDensity(p: Double, biniC: Int, biniV: Double, bini1C: Int, bini1V: Double) -> Double {
    let b_diff = p - biniV
    let p_diff = bini1V - biniV
    //  if p_diff == 0 {
    //    return 0.0
    //  }
    let bp_ratio = b_diff / p_diff
    let inner = Double(bini1C - biniC) * bp_ratio
    return (Double(biniC) + inner) * (1.0 / p_diff)
  }
  private func computeQuantile(x: Double, biniC: Int, biniV: Double,
                               bini1C: Int, bini1V: Double, prevSum: Double) -> Double {
    let d = x - prevSum
    let a = bini1C - biniC
    var u = -1.0
    if a == 0 {
      let offset = d / (Double(biniC + bini1C) / 2.0)
      u = biniV + (offset * (bini1V - biniV))
    } else {
      let b = 2.0 * Double(biniC)
      let c = -2.0 * d
      let z = findZ(compA: Double(a), compB: b, compC: c)
      u = (biniV + (bini1V - biniV) * z!)
    }
    return u
  }
  private func computeSum(x: Double, biniC: Int, biniV: Double,
                          bini1C: Int, bini1V: Double, prevSum: Double) -> Double {
    let bDiff = x - biniV
    let pDiff = bini1V - biniV
    let bp_ratio = bDiff / pDiff
    let i1Term = 0.5 * pow(bp_ratio, 2.0)
    let iTerm = bp_ratio - i1Term
    let first = prevSum + Double(biniC) * iTerm
    let ss = first + Double(bini1C) * i1Term
    return ss
  }
  private func bisect(value: Double) -> Int {
    if let result = self.bins.index(where: {$0.center >= value}) {
      return result
    } else {
      return self.bins.count
    }
  }
  private func bisectLeft(value: Double) -> Int {
    if let result = self.bins.index(where: {$0.center >= value}) {
      return result
    }
    return self.bins.count
  }
  private func bisectRight(value: Double) -> Int {
    if let result = self.bins.index(where: {$0.center > value}) {
      return result
    }
    return self.bins.count
  }
  public func binSums(less: Double?) -> [Double] {
    let max = self.bins.count
    var results = [Double]()
    for i in 0..<max {
      let a = self.bins[i]
      if i + 1 < self.bins.count {
        let b = self.bins[i+1]
        if less == nil || b.center <= less! {
          results.append((Double(a.count) + Double(b.count))/2)
        }
      }
    }
    return results
  }
  private func binDiff(weighted: Bool = false) -> [Double] {
    let max = self.bins.count
    var results = [Double]()
    for i in 0..<max {
      let a = self.bins[i]
      if i + 1 < self.bins.count {
        let b = self.bins[i+1]
        results.append(diff(a: a, b: b, weighted: weighted))
      }
    }
    return results
  }
  private func diff(a: SetBin, b: SetBin, weighted: Bool) -> Double {
    let _E = 2.718281828459045 // should replace with swift builtin
    var diff = b.center - a.center
    if weighted {
      diff *= log(_E + min(Double(a.count), Double(b.count)))
    }
    return diff
  }
}
