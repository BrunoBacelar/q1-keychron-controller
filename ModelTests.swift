import Foundation
import SwiftUI
@main struct ModelTests {
 @MainActor static func main() throws {
  let suite="pt.bbacelar.q1glass.tests.\(UUID().uuidString)";let defaults=UserDefaults(suiteName:suite)!
  defer{defaults.removePersistentDomain(forName:suite)}
  let model=LightingModel(defaults:defaults,startPolling:false)
  assert(model.profiles.count==3)
  model.lighting=Lighting(effect:22,brightness:67,speed:201,hue:93,saturation:134)
  assert(!model.saveProfile(name:"  "))
  assert(model.saveProfile(name:"  Teste  "))
  let test=model.profiles.last!;assert(test.name=="Teste")
  let reloaded=LightingModel(defaults:defaults,startPolling:false)
  assert(reloaded.profiles.last==test)
  reloaded.renameProfile(test,name:"Renomeado");assert(reloaded.profiles.last!.name=="Renomeado")
  reloaded.lighting=Lighting(effect:0,brightness:15,speed:23,hue:55,saturation:123)
  reloaded.updateProfile(test);assert(reloaded.profiles.last!.lighting==reloaded.lighting)
  reloaded.deleteProfile(test)
  let again=LightingModel(defaults:defaults,startPolling:false);assert(again.profiles.count==3)
  for profile in again.profiles { again.deleteProfile(profile) }
  assert(LightingModel(defaults:defaults,startPolling:false).profiles.isEmpty)
  let broken=Data("invalid data".utf8);defaults.set(broken,forKey:LightingModel.profileKey)
  let corrupt=LightingModel(defaults:defaults,startPolling:false);assert(corrupt.profileError != nil)
  assert(defaults.data(forKey:LightingModel.profileKey)==broken)
  corrupt.saveProfile(name:"Recuperado");assert(defaults.data(forKey:"profilesRecovery")==broken)
  assert(!Lighting(effect:23).valid && !Lighting(hue:-1).valid)
  assert(Set(Effect.all.map(\.id))==Set(1...22))
  let raw=try JSONEncoder().encode(test);let decoded=try JSONDecoder().decode(Profile.self,from:raw);assert(decoded==test)
  print("PASS: create/reload/rename/update/delete/empty profiles, corrupt-data recovery, bounds, all 22 effects, Codable round trip")
 }
}
