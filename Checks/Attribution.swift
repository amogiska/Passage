import Foundation
// Standalone regression check. Run twice with the same fresh directory,
// adding --verify on the second run to check disk-backed speaker decisions.
@main struct AttributionChecks {
 static func main() throws {
    guard CommandLine.arguments.count >= 2 else {
        print("Usage: attribution-check <fresh-directory> [--verify]")
        exit(2)
    }
    try checkReopen()
    let scenes:[(String,[Int])] = [
      ("“Look at me.” The entity said that she never liked this.",[0]),
      ("“That way,” O’Neil said.\n“Come back,” O'Neil said.\n“Which?” asked O’Neil.",[1,1,1]),
      ("“Look at me,” Dr. Tess said.\nTess said, “That is all.”\n“Wait,” said Dr. Tess.",[1,1,1]),
      ("“Come here,” Captain Owen said.\n“Now?” replied Owen.\n“Soon,” said Captain Owen.",[1,1,1]),
      ("“Over here,” Owen said.\nThen Tilly said, “Is anybody there?”\n“Look,” Tilly said.",[1,2,2]),
      ("Tess lifted her hand. “No,” she said, “these are mine.”\n“Why?” Bram asked.",[3,3,1]),
      ("“Stop,” he said. Mira laughed.",[0]),
      ("“Wait,” Mira said to Owen. “Stay here.”",[1,1]),
      ("“Wait,” Mira said, looking at Owen. “Stay here.”",[1,1]),
      ("“Wait,” Mira said to Owen. “No,” Owen replied.",[1,2]),
      ("“Ready?” Mira asked. “Yes,” he replied.",[1,0]),
      ("“What?” Mira asked. “Fine,” Owen replied.",[1,2]),
      ("“Wait,” Mira said. “Until morning.”",[1,1]),
      ("“Ready?” Mira asked. “We should go.”",[1,1]),
      ("“Wait.” “Until morning,” Mira said.",[1,1]),
      ("“Wait.”\nMira said.",[1]),
      ("“Wait.” The voice at the door belonged to Mira.",[1]),
      ("“Wait.” It was Mira who spoke.",[1]),
      ("“Wait.” Silence fell. Mira whispered.",[1]),
      ("“Wait,” Mira continued.\n“Until morning.”",[1,1]),
      ("“Wait.\n“Until morning,” Owen said.",[1]),
      ("“Wait,” Mira said. “Until morning,” she added.",[1,1]),
      ("“Wait,” Mira said.\n“Why?” Owen asked.",[1,2]),
      ("“Wait,” Mira said.\n“Why?”",[1,0]),
      ("Mira whispered, “Not yet.” Owen replied, “Now.”",[1,2]),
      ("“Wait,” Mira said.\n“Until morning,” she added.",[1,1]),
      ("“Wait.”\nMira said. “Until morning.”",[1,1]),
      ("“Wait.” Then Mira whispered.",[1]),
      ("Mira said, “Wait.” The room fell silent. Owen replied.",[1]),
      ("“Wait.”\nOwen replied, “Why?”",[0,1]),
      ("“Wait.” said.",[0]),
      ("Mira, who had been waiting at the back of the hall for nearly an hour, suddenly spoke up with a suggestion. “Try the gate?”",[1]),
      ("“Are we late?” Owen also questioned.",[1]),
      ("“Why?” even Tess chimed in as Mira looked away.",[1]),
      ("Luckily, Owen noticed the hesitation and explained, “The ferry is late.”",[1]),
      ("Mira, who was by the door, heard Owen speak up. “Ready?”",[0]),
      ("Mira glanced at Owen and he explained, “Not yet.”",[0]),
      ("“Hello,” Tess said. “Hi,” Owen also replied.",[1,2])
    ]
    var failed=0
    for (i,pair) in scenes.enumerated() {
       let source=Book(pair.0),config=Casting()
       var cast=Cast(source.lines,casting:config)
       if pair.0.hasPrefix("Tess lifted her hand.") {
           config.memory[cast.quotes[0].id]="Tess"
           cast=Cast(source.lines,casting:config)
       }
       if cast.quotes.map(\.role) != pair.1 { failed += 1; print("FAIL",i,cast.quotes.map{$0.name ?? "?"},cast.quotes.map(\.role),"expected",pair.1) }
    }
    print("TOTAL",scenes.count,"failed",failed)
    if failed != 0 { exit(1) }
 }
    static func checkReopen() throws {
        let source = "“That way,” O’Neil said.\n“Come back,” O'Neil said.\n“Why?” Dr. Tess asked.\n“Look,” said Tess.\nThen Tilly said, “Is anybody there?”\n“Who?” said Tilly.\nTess opened the gate. “No,” she said, “stay here.”\n"
        let folder = URL(fileURLWithPath:CommandLine.arguments[1])
        let reopened = CommandLine.arguments.contains("--verify")
        let memory = SpeakerMemory(source:source,folder:folder)
        precondition(reopened == memory.loaded)
        let b=Book(source),config=Casting(memory:memory)
        let index=Cast(b.lines,casting:config)
        let actual=index.quotes.map(\.role)
        print("CAST",reopened,actual)
        if reopened {
            precondition(actual == [1,1,2,2,3,3,2,2])
            precondition(index.quotes.suffix(2).allSatisfy{$0.inferred})
            precondition(memory.assignment("O'Neil")==memory.assignment("O’Neil"))
            print("PASS inferred split quote shared on reopen")
        } else {
            precondition(actual==[1,1,2,2,3,3,0,0])
            memory[index.quotes[6].id]="Tess"
            precondition(!memory.saveFailed)
        }
    }
}
