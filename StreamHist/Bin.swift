import Foundation
import RxSwift
import RxCocoa


/// A "bin" of any number along an X axis of any numeric scale
open class SetBin: Hashable {
  
  /// String identifier
  public var id: String
  /// The mid-point X value of the bin
  public var center: Double = 0
  /// The number of records found in the bin
  public var count: Int = 1
  /// A unique id to reference the Bin's parent Histogram
  public var parentId: String = ""
  
  /// For Hashable
  public var hashValue: Int {
    return id.hashValue
  }
  
  /**
   Initializes a new bin.
   
   - Parameters:
   - center: center location
   - count: number of new occurrences at that Centroid
   - id: Optional identifier
   
   - Returns: A bin.
   */
  
  public init(center: Double, count: Int, parentId: String, id: String? = nil){
    self.id = id ?? UUID().uuidString
    self.center = center
    self.count = count
    self.parentId = parentId
  }
  
  /**
   Merge other bin's values into this one
   
   - Parameters:
   - center: center location
   - count: number of new occurrences at that Centroid
   
   - Returns: updates bin
   */
  func merge(center: Double, count: Int){
    /*
     
     Parameters
     ----------
     rhs : Bin
     The bin that will be merged into this bin.
     */
    let newCount = self.count + count // Summed heights
    var newValue = 0.0
    if newCount >= 0 {
      // Weighted average
      newValue = (self.center * Double(self.count) + center * Double(count)) / Double(newCount)
    } else {
      newValue = 0.0
    }
    self.count = newCount
    self.center = newValue
  }
}
/*


  func merge(_ rhs: Bin){
    /*Merge another bin into this one.
     
     Parameters
     ----------
     rhs : Bin
     The bin that will be merged into this bin.
     */
    let count = self.count + rhs.count // Summed heights
    var value = 0.0
    if count >= 0 {
      // Weighted average
      value = (self.center * Double(self.count) + rhs.center * Double(rhs.count)) / Double(count)
    } else {
      value = 0.0
    }
    self.count = count
    self.center = value
  }
  
  func merge(value: Double, count: Int){
    /*Merge another bin into this one.
     
     Parameters
     ----------
     rhs : Bin
     The bin that will be merged into this bin.
     */
    let newCount = self.count + count // Summed heights
    var newValue = 0.0
    if newCount >= 0 {
      // Weighted average
      newValue = (self.center * Double(self.count) + value * Double(count)) / Double(newCount)
    } else {
      newValue = 0.0
    }
    self.count = newCount
    self.center = newValue
  }
}

*/


// MARK: Hashable
public func == (lhs: SetBin, rhs: SetBin) -> Bool {
  return lhs.center == rhs.center }
public func != (lhs: SetBin, rhs: SetBin) -> Bool {
  return !(lhs.center == rhs.center)
}

/*
// MARK: Comparable
public func < (lhs: Bin, rhs: Bin) -> Bool {
  return !(lhs.center < rhs.center)
}
public func > (lhs: Bin, rhs: Bin) -> Bool {
  return !(lhs.center > rhs.center)
}
*/
// MARK: Addable
public func + (lhs: SetBin, rhs: SetBin) -> SetBin {
  let count = lhs.count + rhs.count // Summed heights
  var center = 0.0
  if count >= 0 {
    // Weighted average
    center = (lhs.center * Double(lhs.count) + rhs.center * Double(rhs.count)) / Double(count)
  } else {
    center = 0.0
  }
  return SetBin(center: center, count: count, parentId: "")
}
 
