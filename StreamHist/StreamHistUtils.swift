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

func estimateAlpha(_ from: Double) -> Double {
  return 2.0 / (from + 1)
}

func findZ(compA: Double, compB: Double, compC: Double) -> Double? {
  let candidateRoots = roots(compA: compA, compB: compB, compC: compC)
  for candidateRoot in candidateRoots {
    if candidateRoot >= 0 && candidateRoot <= 1 {
      return candidateRoot
    }
  }
  return nil
}

func roots(compA: Double, compB: Double, compC: Double) -> [Double] {
  // Super simple quadratic solver.
  var discriminant = pow(compB, 2.0) - (4.0 * compA * compC)
  if discriminant >= 0 {
    discriminant = sqrt(discriminant)
    let x1 = (-compB + discriminant) / (2.0 * compA)
    let x2 = (-compB - discriminant) / (2.0 * compA)
    return [x1, x2]
  }
  return []
}

func linspace(start: Double, stop: Double, num: Int) -> [Double] {
  let itr = (stop - start) / Double(num)
  var result: [Double] = []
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
  
  if primary.domainMin == DBL_MAX && other.domainMin != DBL_MAX {
    primary.domainMin = other.domainMin
  } else if other.domainMin != DBL_MAX {
    primary.domainMin = Double(min(primary.domainMin, other.domainMin))
  }
  if primary.domainMax == DBL_MIN && other.domainMax != DBL_MIN {
    primary.domainMax = other.domainMax
  } else if other.domainMax != DBL_MIN {
    primary.domainMax = Double(max(primary.domainMax, other.domainMax))
  }
  primary.trim()
  return primary
}
