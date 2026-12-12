import Foundation
@main struct LocalizationTests {
 static func main() {
  assert(Q1Strings.text("Iluminação",language:"en")=="Lighting")
  assert(Q1Strings.text("Iluminação",language:"es")=="Iluminación")
  assert(Q1Strings.text("Iluminação",language:"pt")=="Iluminação")
  assert(Q1Strings.text("Ligado por Bluetooth",language:"en")=="Connected over Bluetooth")
  assert(Q1Strings.text("Aplicar perfil Noite",language:"es")=="Aplicar perfil Noite")
  assert(Q1Strings.text("O teclado está com 51% de bateria. Liga-o por cabo para carregar.",language:"en")=="Keyboard battery is at 51%. Connect by cable to charge.")
  for (_,values) in Q1Strings.translations {assert(values.count==2 && values.allSatisfy{ !$0.isEmpty })}
  print("Localization: labels, dynamic messages, profile-name preservation and notifications PASS")
 }
}
