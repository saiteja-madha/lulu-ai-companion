// swift-tools-version: 5.9
import PackageDescription
let package = Package(name:"LuLuAICompanion",platforms:[.macOS(.v13)],products:[.executable(name:"LuLuAICompanion",targets:["LuLuAICompanion"])],targets:[.executableTarget(name:"LuLuAICompanion",path:"Sources",linkerSettings:[.linkedLibrary("sqlite3"),.linkedFramework("ApplicationServices"),.linkedFramework("Security"),.linkedFramework("ServiceManagement"),.linkedFramework("UserNotifications"),.linkedFramework("Network"),.linkedFramework("CryptoKit")])])
