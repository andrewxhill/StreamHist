//
//  StreamHistUtils.swift
//  StreamHist
//
//  Created by Andrew Hill on 1/13/17.
//  Copyright © 2017 Set. All rights reserved.
//

import Foundation

// BEGIN STREAMHIST UTILS //

func ewma(old: Int, new: Int, alpha: Double) -> Int {
  return Int(Double(new)*(1 - alpha) + Double(old)*alpha)
}

func _estimate_alpha(_ N: Double) -> Double {
  return 2.0 / (N + 1)
}

func _find_z(a: Double, b: Double, c: Double) -> Double? {
  let candidate_roots = roots(a: a, b: b, c: c)
  for candidate_root in candidate_roots {
    if candidate_root >= 0 && candidate_root <= 1{
      return candidate_root
    }
  }
  return nil
}

func roots(a: Double, b: Double, c: Double) -> Array<Double> {
  // Super simple quadratic solver.
  var d = pow(b,2.0) - (4.0 * a * c)
  if d >= 0 {
    d = sqrt(d)
    let x1 = (-b + d)/(2.0*a)
    let x2 = (-b - d)/(2.0*a)
    return [x1, x2]
  }
  return []
}

func linspace(start: Double, stop: Double, num: Int) -> Array<Double> {
  let itr = (stop - start) / Double(num)
  var result: Array<Double> = []
  var curr = start
  result.append(start)
  while curr < stop {
    curr += itr
    result.append(curr)
  }
  return result
}


public func mergeHistograms(primary: StreamHist, other: StreamHist, kmax: Int? = nil) -> StreamHist {
  if other.total == 0 {   // Probably using sum here...
    return primary
  }
  for b in other.bins {
    b.parentId = primary.id
    primary.sortedInsert(b)
  }
  primary.total += other.total
  
  if kmax != nil {
    primary.kmax = kmax!
  } else if other.kmax > primary.kmax {
    primary.kmax = other.kmax
  }
  
  if primary._min == DBL_MAX && other._min != DBL_MAX {
    primary._min = other._min
  } else if other._min != DBL_MAX {
    primary._min = Double(min(primary._min, other._min))
  }
  if primary._max == DBL_MIN && other._max != DBL_MIN {
    primary._max = other._max
  } else if other._max != DBL_MIN {
    primary._max = Double(max(primary._max, other._max))
  }
  primary.trim()
  return primary
}
