// swift-tools-version: 5.9
import PackageDescription
let package = Package(name:"Matchday", platforms:[.iOS(.v17),.macOS(.v13)], targets:[
.target(name:"Matchday",path:"Domain"),.testTarget(name:"MatchdayTests",dependencies:["Matchday"],path:"Tests")
])
