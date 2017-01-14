//
//  StreamHistTestUtils.swift
//  StreamHist
//
//  Created by Andrew Hill on 1/13/17.
//  Copyright © 2017 Set. All rights reserved.
//

import Foundation
import SwiftyJSON

public class Uniform {
  // a and b are endpoints, that is
  // values will be distributed uniformly between points a and b
  var pointA: Double
  var pointB: Double

  public init(_ pointA: Double, _ pointB: Double) {
    self.pointA = pointA
    self.pointB = pointB
  }

  public func Quantile(_ point: Double) -> Double {
    if point >= 0 && point <= 1 {
      return point * (pointB - pointA) + pointA
    }
    return Double.nan
  }

  // single continuous Random value
  public func Random() -> Double {
    return self.Quantile(Double(drand48()))
  }

  // array of discrete Random values
  public func Random(_ num: Int) -> [Double] {
    var results: [Double] = []
    for _ in 0..<num {
      results.append(self.Random())
    }
    return results
  }
}

public class Normal {
  // mean and variance
  var mean: Double
  var variance: Double

  public init(_ mean: Double, _ variance: Double) {
    self.mean = mean
    self.variance = variance
  }

  public func Quantile(_ point: Double) -> Double {
    return self.mean + pow(self.variance * 2, 0.5) * self.erfinv(2 * point - 1)
  }
  // single continuous Random value
  public func Random() -> Double {
    return self.Quantile(Double(drand48()))
  }
  // array of discrete Random values
  public func Random(_ num: Int) -> [Double] {
    var results: [Double] = []
    for _ in 0..<num {
      results.append(self.Random())
    }
    return results
  }

  public func erfinv(_ input: Double) -> Double {
    let center = 0.7
    let a = [ 0.886226899, -1.645349621, 0.914624893, -0.140543331]
    let b = [-2.118377725, 1.442710462, -0.329097515, 0.012229801]
    let c = [-1.970840454, -1.624906493, 3.429567803, 1.641345311]
    let d = [ 3.543889200, 1.637067800]
    if abs(input) <= center {
      let z = pow(input, 2)
      let num = (((a[3]*z + a[2])*z + a[1])*z) + a[0]
      let den = ((((b[3]*z + b[2])*z + b[1])*z + b[0])*z + 1.0)
      var x = input*num/den
      x = x - (erf(x) - input)/(2.0/sqrt(M_PI)*exp(-x*x))
      x = x - (erf(x) - input)/(2.0/sqrt(M_PI)*exp(-x*x))
      return x
    } else if abs(input) > center && abs(input) < 1.0 {
      let z = pow(-log((1.0-abs(input))/2), 0.5)
      let num = ((c[3]*z + c[2])*z + c[1])*z + c[0]
      let den = (d[1]*z + d[0])*z + 1
      // should use the sign public static function instead of pow(pow(y,2),0.5)
      var x = input/pow(pow(input, 2), 0.5)*num/den
      x = x - (erf(x) - input)/(2.0/sqrt(M_PI)*exp(-x*x))
      x = x - (erf(x) - input)/(2.0/sqrt(M_PI)*exp(-x*x))
      return x
    } else if abs(input) == 1 {
      return input*Double(Int.max)
    } else {
      // this should throw an error instead
      return Double.nan
    }
  }
}

func makeNormal(_ size: Int) -> [Double] {
  let n = Normal(0, 1.0)
  return Array(0..<size).map { _ in n.Random() }
}

func makeUniform(_ size: Int) -> [Double] {
  let u = Uniform(0.0, 1.0)
  return Array(0..<size).map { _ in u.Random() }
  //  return Array(0..<size).map{ t in Double(Float(arc4random()) / Float(UINT32_MAX)) * 2 - 1 }
}

func about(_ val1: Int, _ val2: Int, _ epsilon: Double) -> Bool {
  return about(Double(val1), Double(val2), epsilon)
}

func about(_ val1: Double, _ val2: Double, _ epsilon: Double) -> Bool {
  return abs(val1 - val2) <= epsilon
}

func FakeRandomPointArray(num: Int = 50) -> [(Double, Double)] {
  // used for creating random point sets
  var result = [(Double, Double)]()
  for _ in 1...num {
    result.append((
      Double(arc4random()) / Double(UINT32_MAX),
      Double(arc4random()) / Double(UINT32_MAX))
    )
  }
  return result
}

func FakeClusterPointArray(num: Int = 100, means: [(Double, Double)], range: Double = 1.0) -> [(Double, Double)] {
  // used for creating random point sets
  var result: [(Double, Double)] = []
  for mean in means {
    for _ in 1...(num/2) {
      let xy = makeNormal(2)
      result.append((mean.0 + xy[0]*0.001, mean.1+xy[1]*0.001))
    }
    for _ in 1...(num/2) {
      let xy = makeUniform(2)
      result.append((xy[0] * (2 * range) - range, xy[1] * (2 * range) - range))
    }
  }
  return result
}

private var nextNextGaussian: Double? = {
  srand48(Int(arc4random())) //initialize drand48 buffer at most once
  return nil
}()

func nextGaussian() -> Double {
  if let gaussian = nextNextGaussian {
    nextNextGaussian = nil
    return gaussian
  } else {
    var v1, v2, s: Double

    repeat {
      v1 = 2 * drand48() - 1
      v2 = 2 * drand48() - 1
      s = v1 * v1 + v2 * v2
    } while s >= 1 || s == 0

    let multiplier = sqrt(-2 * log(s)/s)
    nextNextGaussian = v2 * multiplier
    return v1 * multiplier
  }
}
