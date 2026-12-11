import Foundation
let c = Connection(name:"Warp",path:"/Applications/Warp.app",pid:"12",endpoint:"ingest.sentry.io",ip:"1.2.3.4",port:"443 (TCP)",timestamp:"Time stamp: 01:00:00")
let k = DecisionKey(c,fingerprint:"TEAM:hash")
let now = Date()
let a = Approval(key:k,action:.block,expires:now.addingTimeInterval(10))
assert(approvedAction([a],key:k,now:now) == .block)
assert(approvedAction([a],key:DecisionKey(c,fingerprint:"TEAM:new"),now:now) == nil)
assert(approvedAction([a],key:k,now:now.addingTimeInterval(11)) == nil)
assert(approvedAction([a],key:nil,now:now) == nil)
assert(c.researchable)
for host in ["127.0.0.1","2606:4700::1","home.local","machine.tail.ts.net","localhost","a.internal","bad.com/path"] { let x = Connection(name:c.name,path:c.path,pid:c.pid,endpoint:host,ip:c.ip,port:c.port,timestamp:c.timestamp); assert(!x.researchable) }
for ip in ["10.0.0.1", "192.0.2.1", "192.88.99.1", "fd00::1", "2001:db8::1", "invalid"] {
    let hostnameAlert = Connection(name: c.name, path: c.path, pid: c.pid, endpoint: "service.example.com",
                                   ip: ip, port: c.port, timestamp: c.timestamp)
    assert(!hostnameAlert.researchable)
    let literalAlert = Connection(name: c.name, path: c.path, pid: c.pid, endpoint: ip,
                                  ip: ip, port: c.port, timestamp: c.timestamp)
    assert(literalAlert.publicResearchIP == nil)
}
let publicIPAlert = Connection(name: c.name, path: c.path, pid: c.pid, endpoint: c.ip,
                               ip: c.ip, port: c.port, timestamp: c.timestamp)
assert(!publicIPAlert.researchable && publicIPAlert.publicResearchIP == c.ip)
let d = try decodeAdvice("{\"action\":\"block\",\"reason\":\"Telemetry\",\"category\":\"Diagnostics\",\"regex\":null}",sources:["https://example.com","http://bad.com"])
assert(d.action == .block && d.sources == ["https://example.com"])
do { _ = try decodeAdvice("{\"action\":\"execute\"}",sources:[]); fatalError("Accepted malformed response") } catch {}
print("Core policy and parser tests passed")
assert(canApproveRecommendation(d,expected:.block,paused:false,rejected:false,submitted:false))
assert(!canApproveRecommendation(d,expected:.allow,paused:false,rejected:false,submitted:false))
assert(!canApproveRecommendation(d,expected:.block,paused:true,rejected:false,submitted:false))
assert(!canApproveRecommendation(d,expected:.block,paused:false,rejected:true,submitted:false))
assert(!canApproveRecommendation(d,expected:.block,paused:false,rejected:false,submitted:true))
assert(!canApproveRecommendation(.review("unknown"),expected:nil,paused:false,rejected:false,submitted:false))
let legacy = try JSONEncoder().encode(Audit(label:"test",action:"block",detail:"old"))
assert(try! JSONDecoder().decode(Audit.self,from:legacy).advice == nil)
print("Explicit approval and history compatibility tests passed")

let complete = Data("data: {\"type\":\"response.completed\",\"response\":{\"status\":\"completed\",\"output\":[]}}\n\n".utf8)
let planResult = try completedPlanResponse(complete)
assert(planResult["status"] as? String == "completed")
for incomplete in ["data: {\"type\":\"response.output_text.delta\"}\n", "data: {\"type\":\"response.failed\"}\n", "data: not-json\n"] { do { _ = try completedPlanResponse(Data(incomplete.utf8)); fatalError("Accepted incomplete stream") } catch {} }
print("ChatGPT completion parser tests passed")

for (json, expected) in [("{\"action\":\"allow\"}", "Missing key at reason"), ("{\"action\":\"allow\",\"reason\":42,\"category\":\"test\"}", "Type mismatch at reason")] {
    do { _ = try decodeAdvice(json, sources: []); fatalError("Expected decoder failure") } catch { assert(diagnosticError(error) == expected) }
}
assert(diagnosticError(URLError(.timedOut)) == "Network error code -1001")
print("Diagnostic error classification tests passed")

let suggestedRule = try decodeAdvice(
    #"{"action":"allow","reason":"Required during startup","category":"Core functionality","duration":"process_lifetime","regex":null}"#,
    sources: ["https://example.com"]
)
assert(suggestedRule.modelVerdict == .allow && suggestedRule.duration == .processLifetime)
assert(d.duration == nil)
let unverifiedRule = Advice(action: .review, reason: "Possible service endpoint", category: "Unknown",
                            regex: nil, duration: .once, unverifiedVerdict: .allow)
assert(unverifiedRule.modelVerdict == .allow && unverifiedRule.action == .review)
print("Advisory rule details and legacy compatibility tests passed")
