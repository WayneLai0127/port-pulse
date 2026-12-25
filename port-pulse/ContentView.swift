import SwiftUI

struct ContentView: View {
    @EnvironmentObject var monitor: PortMonitor
    
    var body: some View {
        VStack {
            Text("Port Status Code: \(monitor.status.rawValue)")
            Text("Currently this is a menu bar focused app, feel free to close this window")
        }.padding(.all)
    }
}
