import Foundation
struct AttributionCase {
    let id:String, scene:String, target:String, expected:String
    init(_ id:String,_ scene:String,_ target:String,_ expected:String) {
        self.id = id; self.scene = scene; self.target = target; self.expected = expected
    }
}
let examples:[AttributionCase] = [
    .init("postposed","Owen waited. “I brought the key,” Mira said.","I brought the key","Mira"),
    .init("before","Owen replied, “The latch is broken.”","The latch is broken","Owen"),
    .init("inversion","Mira was silent. “Stay here,” whispered Owen.","Stay here","Owen"),
    .init("addressee","“Owen, are you there?” Mira called.","Owen, are you there?","Mira"),
    .init("interrupted","“I was,” Owen said, “waiting for you.”","waiting for you","Owen"),
    .init("listener","Mira said to Owen, “The tide is rising.”","The tide is rising","Mira"),
    .init("action","Mira lifted the latch. “This one is open.”","This one is open","Mira"),
    .init("pronoun","Mira stood alone. She whispered, “Nobody came.”","Nobody came","Mira"),
    .init("reply","“Who has the map?” Mira asked.\n“I do.” Owen held it up.","I do.","Owen"),
    .init("rival","While Owen watched, Mira said, “Let me try.”","Let me try.","Mira"),
    .init("nested","“He said ‘run’ twice,” Owen explained.","He said ‘run’ twice","Owen"),
    .init("anonymous","Mira and Owen sat together. Someone in the crowd shouted, “Duck!”","Duck!","Unknown"),
    .init("ambiguity","Mira and Owen waited.\n“Ready?”","Ready?","Unknown"),
    .init("third","“Please leave,” said Quinn.","Please leave","Unknown"),
    .init("competing","Mira asked Owen to wait. “I will,” he replied.","I will","Owen"),
    .init("name_inside","“Mira said the lock is broken,” Owen replied.","Mira said the lock is broken","Owen")
]

let challenge:[AttributionCase] = [
    .init("address","“Mira, come in,” said Owen.","Mira, come in","Owen"),
    .init("action only","Owen touched his throat. The room went quiet. “That hurt.”","That hurt","Owen"),
    .init("contrast","Owen did not answer. Instead, Mira replied, “We will stay.”","We will stay","Mira"),
    .init("separate beat","“It is here.” Mira shut the case. “Look.”","Look.","Mira"),
    .init("same pronoun","Mira and Lena both turned. She asked, “Who rang?”","Who rang","Unknown"),
    .init("unclear","The radio crackled. “Can anyone hear me?”","Can anyone hear me","Unknown"),
    .init("object","Owen showed Mira the book and asked, “Did you write this?”","Did you write this","Owen"),
    .init("report","“Owen told me to wait,” Mira explained.","Owen told me to wait","Mira"),
    .init("unseen","“I found them,” the guard said.","I found them","Unknown"),
    .init("switch","“Wait!” Mira cried. “What for?” Owen asked.","What for","Owen"),
    .init("multiple","Mira whispered, “Not yet.” Owen replied, “Now.”","Now.","Owen"),
    .init("split","“One more thing,” said Mira, “before you leave.”","before you leave","Mira")
]
