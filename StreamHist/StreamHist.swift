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
  public var bins = Array<SetBin>()
  /// allows for extents growth by targeting average width
  public var averageWidth: Int = 60*300
  /// creates the maximum allowable bins, autoscales with more information
  public var kmax: Int = 48
  /// tracks the maximum known extent
  public var _min: Double = DBL_MAX
  /// creates the minimum known extent
  public var _max: Double = DBL_MIN
  /// count of the total added records
  public var total: Int = 0
  
  public var freeze: Int = -1
  public var weighted: Bool = false
  public var missing_count: Int = 0
  
  /// Boolean exponentially weighted streaming histogram.
  public var is_exponential: Bool = true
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
    if self.is_exponential {
      self.update_total(count)
    } else {
      self.update_total()
    }
    
    if self._min == DBL_MAX || self._min > x {
      self._min = x
    }
    
    if self._max == DBL_MIN || self._max < x {
      self._max = x
    }
    self.insert(x: x, count: count)
  }
  
  
  /**
   Inserts a new Bin at the proper index location
   
   - Parameters:
   - new: the Bin to insert
   
   - Returns: properly sorted array
   */
  public func sortedInsert (_ new: SetBin){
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
        }else{
          self.bins[idx].count += count
          update.changed.insert(self.bins[idx])
        }
      }else{
        self.sortedInsert(b)
      }
      update.added.insert(b)
    }
    
    // in-line trim function 
    while self.bins.count > self.kmax {
      let diffs = bin_diff(weighted: self.weighted)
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
      let diffs = bin_diff(weighted: self.weighted)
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
  public func resort (at: Int){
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
    } else{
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
    if self.total == 0{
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
    if x < self._min || x > self._max {
      dd = 0.0
    } else if x == self._min && x == self._max {
      dd = DBL_MAX
    } else if let _ = self.bins.index(where: {$0.center == x}) {
      let high = x.nextUp
      let low = x.nextDown
      dd = (self.density(low) + self.density(high)) / 2.0
    } else {
      var bin_iC = 0
      var bin_iV = self._min
      if let bin_i = self.lower(x) {
        bin_iC = bin_i.count
        bin_iV = bin_i.center
      }
      var bin_i1C = 0
      var bin_i1V = self._max
      if let bin_i1 = self.higher(x) {
        bin_i1C = bin_i1.count
        bin_i1V = bin_i1.center
      }
      
      dd = _compute_density(p: x, bin_iC: bin_iC, bin_iV: bin_iV, bin_i1C: bin_i1C, bin_i1V: bin_i1V)
    }
    return dd
  }
  
  /// Return the estimated number of points in the interval [−∞, b].
  public func sum(_ x: Double) -> Double {
    var ss = 0.0
    if x >= self._max {
      ss = Double(self.total)
    } else if x == self.bins.last?.center {
      // Shortcut for when i == max bin (see Steps 3-6)
      let last = self.bins.last
      ss = Double(self.total) - (Double((last?.count)!) / 2.0)
      
    } else if x >= self._min {
      
      var bin_iC = 0
      var bin_iV = self._min
      if let bin_i = self.floor(x) {
        bin_iC = bin_i.count
        bin_iV = bin_i.center
      }
      
      var bin_i1C = 0
      var bin_i1V = self._max
      if let bin_i1 = self.higher(x) {
        bin_i1C = bin_i1.count
        bin_i1V = bin_i1.center
      }
      
      var prev_sum = Double(self.bins[0].count) / 2.0
      if bin_iV != self._min {
        let temp = bin_sums(less: x)
        if temp.count > 0 {
          prev_sum = temp.reduce(0, +)
          
        }else{
          prev_sum = 0.0
        }
      }
      //      ss = _compute_sum(x: x, bin_i: bin_i!, bin_i1: bin_i1!, prev_sum: prev_sum)
      ss = _compute_sum(x: x, bin_iC: bin_iC, bin_iV: bin_iV, bin_i1C: bin_i1C, bin_i1V: bin_i1V, prev_sum: prev_sum)
    }
    return ss
  }
  
  
  /**
   Return the estimated data value for the given quantile(s).
   
   The requested quantile(s) must be between 0 && 1. Note that even if a
   single quantile is input, a list is always returned.
   */
  public func quantiles(_ q: Double) -> Double {
    let temp = bin_sums(less: nil)
    //    var sums = list(accumulate(temp))
    var sum = 0.0
    let sums = temp.map { (sum += $0, sum).1 }
    
    let target_sum = q * Double(self.total)
    
    if q <= 0 {
      return self._min
    } else if q >= Double(self.total) {
      return self._max
    } else {
      let idx = sums.index(where: {$0 >= target_sum})!
      let bin_i = self.bins[idx]
      var idx2 = idx
      if idx < sums.count {
        idx2 += 1
      }
      let bin_i1 = self.bins[idx2]
      
      var prev_sum = 0.0
      if idx > 0 {
        prev_sum = sums[idx-1]
      }
      return _compute_quantile(x: target_sum, bin_iC: bin_i.count, bin_iV: bin_i.center, bin_i1C: bin_i1.count, bin_i1V: bin_i1.center, prev_sum: prev_sum+1)
    }
  }
  
  
  // MARK: StreamHist to StreamHist methods
  
  /**
   Scales down each bin's total count value
   
   - Parameters:
   - exclude: any bin index to skip
   
   - Returns: A new count for each bin
   */
  public func scale_down(exclude: [Int]) {
    for (i, b) in self.bins.enumerated() {
      if exclude.contains(i) {
        b.count = ewma(old: b.count, new: 0, alpha: self.alpha)
      }
    }
  }
  
  /* This should be handled externally!
   
  /**
   Merge another StreamHist object into this one.
   
   - Parameters:
   - other: A StreamHist to merge into this StreamHist
   - kmax: Optional final kmax if other than the max(self.kmax, other.kmax)
   
   - Returns: updated streamhist
   */
  public func mergeHistogram(_ other: StreamHist, kmax: Int? = nil) {
    //
    // This method implements Algorithm 2 (Merge) in ref [1].
    
    if other.total == 0 {   // Probably using sum here...
      return
    }
    for b in other.bins {
      b.parentId = self.id
      self.sortedInsert(b)
    }
    self.total += other.total
    
    if kmax != nil {
      self.kmax = kmax!
    } else if other.kmax > self.kmax {
      self.kmax = other.kmax
    }
    
    if self._min == DBL_MAX && other._min != DBL_MAX {
      self._min = other._min
    } else if other._min != DBL_MAX {
      self._min = Double(min(self._min, other._min))
    }
    if self._max == DBL_MIN && other._max != DBL_MIN {
      self._max = other._max
    } else if other._max != DBL_MIN {
      self._max = Double(max(self._max, other._max))
    }
    self.trim()
  }
  */
  
  // MARK: Private
  
  /// this funciton allows our # bins to grow as we receive more data
  /// so histograms remain informative even with relatively no data, e.g. init maxbins
  /// but as we get more data, the bin count goes up
  private func growKmax() {
    let newBins = Int((self._max - self._min) / Double(self.averageWidth))
    if self.kmax < newBins {
      self.kmax = newBins
    }
  }
  
  /// Update the internally-stored total number of points.
  private func update_total(_ count: Int = 1){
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
      idx = self.bisect_left(value: p)
    } else {
      idx = self.bisect_left(value: p) - 1
    }
    
    if idx >= 0 {
      return self.bins[idx]
    }
    return nil
  }
  
  private func ceiling(_ p: Double) -> SetBin? {
    var idx = self.bisect_right(value: p)
    if let _ = self.bins.index(where: {$0.center == p}) {
      idx = idx - 1
    }
    if idx < self.bins.count {
      return self.bins[idx]
    }
    return nil
  }
  
  private func lower(_ p: Double ) -> SetBin? {
    let idx = self.bisect_left(value: p) - 1
    if idx >= 0 {
      return self.bins[idx]
    }
    return nil
  }
  
  private func higher(_ p: Double ) -> SetBin? {
    let idx = self.bisect_right(value: p)
    if idx < self.bins.count {
      return self.bins[idx]
    }
    return nil
  }

  /// Finding the density starting from the sum.
  private func _compute_density(p: Double, bin_iC: Int, bin_iV: Double, bin_i1C: Int, bin_i1V: Double) -> Double {
    let b_diff = p - bin_iV
    let p_diff = bin_i1V - bin_iV
    //  if p_diff == 0 {
    //    return 0.0
    //  }
    let bp_ratio = b_diff / p_diff
    
    let inner = Double(bin_i1C - bin_iC) * bp_ratio
    return (Double(bin_iC) + inner) * (1.0 / p_diff)
  }
  
  private func _compute_quantile(x: Double, bin_iC: Int, bin_iV: Double, bin_i1C: Int, bin_i1V: Double, prev_sum: Double) -> Double {
    let d = x - prev_sum
    let a = bin_i1C - bin_iC
    var u = -1.0
    if a == 0 {
      let offset = d / (Double(bin_iC + bin_i1C) / 2.0)
      u = bin_iV + (offset * (bin_i1V - bin_iV))
    } else {
      let b = 2.0 * Double(bin_iC)
      let c = -2.0 * d
      let z = _find_z(a: Double(a), b: b, c: c)
      u = (bin_iV + (bin_i1V - bin_iV) * z!)
    }
    return u
  }
  
  private func _compute_sum(x: Double, bin_iC: Int, bin_iV: Double, bin_i1C: Int, bin_i1V: Double, prev_sum: Double) -> Double {
    let b_diff = x - bin_iV
    let p_diff = bin_i1V - bin_iV
    let bp_ratio = b_diff / p_diff
    
    let i1Term = 0.5 * pow(bp_ratio, 2.0)
    let iTerm = bp_ratio - i1Term
    
    let first = prev_sum + Double(bin_iC) * iTerm
    let ss = first + Double(bin_i1C) * i1Term
    return ss
  }
  
  private func bisect (value: Double) -> Int {
    if let result = self.bins.index(where: {$0.center >= value}) {
      return result
    } else {
      return self.bins.count
    }
  }
  
  private func bisect_left(value: Double) -> Int {
    if let result = self.bins.index(where: {$0.center >= value}) {
      return result
    }
    return self.bins.count
  }
  
  private func bisect_right(value: Double) -> Int {
    if let result = self.bins.index(where: {$0.center > value}) {
      return result
    }
    return self.bins.count
  }
  
  public func bin_sums(less: Double?) -> Array<Double> {
    let max = self.bins.count
    var results: Array<Double> = []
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
  
  private func bin_diff(weighted: Bool = false) -> Array<Double> {
    let max = self.bins.count
    var results: Array<Double> = []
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


