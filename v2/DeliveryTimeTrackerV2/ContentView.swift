import SwiftUI
import CoreData

// MARK: - AddStoreView

struct AddStoreView: View {
    @Environment(\.managedObjectContext) private var viewContext

    @State private var storeName = ""
    @State private var address = ""
    @State private var caseCount: Int64 = 0
    
    var body: some View {
        Form {
            TextField("Store Name", text: $storeName)
            TextField("Address", text: $address)
            TextField("Case Count", value: $caseCount, formatter: NumberFormatter())
            
            Button(action: addStore) {
                Text("Add Store")
            }
        }
        .navigationTitle("Add Delivery")
    }
    
    private func addStore() {
        let newStore = DeliveryEntity(context: viewContext)
        newStore.storeName = storeName
        newStore.address = address
        newStore.caseCount = caseCount
        newStore.date = Date() // Initialize with current date
        
        do {
            try viewContext.save()
        } catch {
            print("Error saving store: \(error)")
        }
    }
}

// MARK: - ContentView

struct ContentView: View {
    @Environment(\.managedObjectContext) private var viewContext

    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \DeliveryEntity.date, ascending: true)], animation: .default)
    private var deliveries: FetchedResults<DeliveryEntity>
    
    var body: some View {
        NavigationView {
            VStack {
                // Show the list of deliveries
                List {
                    ForEach(deliveries) { delivery in
                        VStack(alignment: .leading) {
                            Text("Store: \(delivery.storeName ?? "Unknown Store")")
                            Text("Address: \(delivery.address ?? "Unknown Address")")
                            Text("Cases: \(delivery.caseCount)")
                        }
                    }
                }
                
                NavigationLink("Add New Delivery", destination: AddStoreView())
            }
            .navigationTitle("Delivery Tracker")
        }
    }
}

// MARK: - Preview

struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView().environment(\.managedObjectContext, PersistenceController.preview.container.viewContext)
    }
}
