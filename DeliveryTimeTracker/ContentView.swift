import SwiftUI
import CoreData
import Foundation
import CoreLocation
import MapKit
import Combine
import PhotosUI // Import PhotosUI for PhotosPickerItem
import Vision
import AVFoundation

// MARK: - GeocodingCache Singleton Class
class GeocodingCache {
    static let shared = GeocodingCache()
    private init() {}
    
    private var cache: [String: CLLocation] = [:]
    private var geocodingQueue: [(address: String, completion: (CLLocation?) -> Void)] = []
    private var isGeocoding: Bool = false
    
    /// Retrieves the cached location for a given address if available.
    func getLocation(for address: String) -> CLLocation? {
        return cache[address.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)]
    }
    
    /// Sets the cached location for a given address.
    func setLocation(_ location: CLLocation, for address: String) {
        cache[address.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)] = location
    }
    
    /// Queues a geocoding request to ensure rate limits are respected.
    func geocode(address: String, completion: @escaping (CLLocation?) -> Void) {
        let normalizedAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)

        // Check cache first
        if let cachedLocation = getLocation(for: normalizedAddress) {
            completion(cachedLocation)
            return
        }
        
        // Append to queue
        geocodingQueue.append((address: normalizedAddress, completion: completion))
        
        // Start processing if not already
        processQueue()
    }
    
    /// Processes the geocoding queue, ensuring only one request is active at a time.
    private func processQueue() {
        guard !isGeocoding, !geocodingQueue.isEmpty else { return }
        isGeocoding = true
        
        let currentRequest = geocodingQueue.removeFirst()
        let geocoder = CLGeocoder()
        
        geocoder.geocodeAddressString(currentRequest.address) { placemarks, error in
            var location: CLLocation? = nil
            if let placemark = placemarks?.first, let loc = placemark.location {
                location = loc
                self.setLocation(loc, for: currentRequest.address)
            }
            
            if let error = error {
                Logger.shared.log("Geocoding error for address '\(currentRequest.address)': \(error.localizedDescription)")
            } else if location == nil {
                Logger.shared.log("No location found for address: \(currentRequest.address)")
            }
            
            // Execute the completion handler
            currentRequest.completion(location)
            
            self.isGeocoding = false
            self.processQueue() // Process the next request in the queue
        }
    }
}



// MARK: - StatusViewModel
class StatusViewModel: ObservableObject {
    @Published var currentStatus: String = ""
}

// MARK: - EstimatedStopInfo Struct
struct EstimatedStopInfo {
    var estimatedArrivalTime: String
    var travelTime: String
    var serviceTime: String
}

// MARK: - ContentView
struct ContentView: View {
    @Environment(\.managedObjectContext) private var viewContext // <-- Add this line
    @StateObject private var statusViewModel = StatusViewModel()
    
    var body: some View {
        NavigationStack {
            AddStopView()
                .environment(\.managedObjectContext, viewContext) // <-- Inject the viewContext here
                .environmentObject(statusViewModel) // Inject into environment
                .onAppear {
                    print("Testing: ContentView has appeared and logging has started.")
                }
        }
    }
}

// MARK: - AddStopView (Main Page)
struct AddStopView: View {
    @Environment(\.managedObjectContext) private var viewContext
    @EnvironmentObject var statusViewModel: StatusViewModel

    @State private var storeName = "Wendy's"
    @State private var address = ""
    @State private var caseCount: Int64 = 0
    @State private var estimatedTimes: [String: EstimatedStopInfo] = [:]
    @State private var selectedStoreAddresses: [String] = []
    @State private var isAddressDropdownVisible = false
    @State private var isEstimate: Bool = true
    @State private var showSavedStoresView = false
    @State private var filteredAddresses: [String] = []
    @State private var departureTime = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var showStoredDataView = false
    @State private var quickSelectTime = "Select"
    @State private var showTrackingView = false
    @State private var currentStops: [DeliveryEntity] = []
    @State private var selectedSavedRoute: String = ""
    @State private var bulkStopsInput: String = "" // Add this state variable

    // DateFormatter to parse and format arrival times consistently
    private var dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "h:mm a"
        return formatter
    }()

    // Modify deliveries to be a @State variable instead of @FetchRequest
    @State private var deliveries: [DeliveryEntity] = []

    // MARK: - New @State properties for route management
    @State private var routeNumber: String = ""
    @State private var savedRouteNumbers: [String] = []

    // Hardcoded Store Names (accessible throughout the struct)
    let storeNames = ["Test", "Wendy's", "Papa Murphy's", "Texas Roadhouse", "Einstein Bagels", "Panda Express", "Bubba's", "Panera"]

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                Form {
                    // MARK: - Route Section
                    Section(header: Text("Route")) {
                        TextField("Enter Route Number", text: $routeNumber)
                            .keyboardType(.numberPad)

                        if !savedRouteNumbers.isEmpty {
                            Picker("Select Saved Route", selection: $selectedSavedRoute) {
                                ForEach(savedRouteNumbers, id: \.self) { route in
                                    Text(route).tag(route)
                                }
                            }
                            .pickerStyle(MenuPickerStyle())
                            .onChange(of: selectedSavedRoute) { newValue in
                                routeNumber = newValue
                                loadRoute()
                            }
                        }
                        HStack {
                            Button("Load Route") {
                                loadRoute()
                            }
                            .buttonStyle(.bordered)

                            Button("Save Route") {
                                saveRoute()
                            }
                            .buttonStyle(.bordered)
                        }
                    }

                    // MARK: - Departure Time Section
                    Section(header: Text("Departure Time")) {
                        HStack {
                            DatePicker("Select Time", selection: $departureTime, displayedComponents: .hourAndMinute)
                                .labelsHidden()
                            Picker("Quick Select", selection: $quickSelectTime) {
                                Text("Select").tag("Select")
                                Text("Now").tag("Now")
                                Text("5 minutes").tag("5 minutes")
                                Text("10 minutes").tag("10 minutes")
                                Text("15 minutes").tag("15 minutes")
                                Text("30 minutes").tag("30 minutes")
                                Text("1 hour").tag("1 hour")
                            }
                            .pickerStyle(MenuPickerStyle())
                            .onChange(of: quickSelectTime) { newValue in
                                updateDepartureTime(quickSelectTime: newValue)
                            }
                        }
                    }

                    // MARK: - Store Selection Section
                    Section(header: Text("Select Store")) {
                        Picker("Select Store", selection: $storeName) {
                            ForEach(storeNames, id: \.self) { store in
                                Text(store).tag(store)
                            }
                        }
                        .pickerStyle(MenuPickerStyle())
                        .onAppear {
                            if !storeNames.contains(storeName) {
                                storeName = "Wendy's"
                            }
                        }
                        .onChange(of: storeName) { newValue in
                            loadStoreAddresses(storeName: newValue)
                        }

                        // Address Text Field with suggestions
                        TextField("Enter a New Address", text: $address)
                            .fixedSize(horizontal: false, vertical: true)
                            .onChange(of: address) { newValue in
                                filterAddresses(query: newValue)
                            }
                            .autocapitalization(.none)
                            .disableAutocorrection(true)

                        // Case Count Input
                        TextField("Case Count", value: $caseCount, formatter: NumberFormatter())
                            .keyboardType(.numberPad)
                    }

                    // MARK: - Bulk Stops Input Section
                    Section(header: Text("Bulk Stops Input")) {
                        TextEditor(text: $bulkStopsInput)
                            .frame(height: 150)
                            .border(Color.gray, width: 1)
                            .padding()
                        Button(action: {
                            processBulkStopsInput()
                        }) {
                            Text("Add Bulk Stops")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .padding()
                    }
                }

                // Address Suggestions Dropdown outside the Form
                if !filteredAddresses.isEmpty {
                    List {
                        ForEach(filteredAddresses, id: \.self) { suggestedAddress in
                            Button(action: {
                                address = suggestedAddress
                                filteredAddresses = []  // Clear suggestions after selection
                            }) {
                                Text(suggestedAddress)
                            }
                        }
                    }
                    .frame(maxHeight: 150)
                }

                // MARK: - Actions Section
                VStack {
                    // Add Stop Button
                    Button(action: {
                        addStop()
                    }, label: {
                        Text("Add Stop")
                            .frame(maxWidth: .infinity)
                    })
                    .buttonStyle(.borderedProminent)

                    // First row of buttons
                    HStack {
                        // Generate Expected Times Button
                        Button(action: generateExpectedTimes) {
                            Text("Generate Times")
                                .font(.caption)
                                .padding(5)
                                .background(Color.green)
                                .foregroundColor(.white)
                                .cornerRadius(5)
                        }

                        // Clear List Button
                        Button(action: clearCurrentList) {
                            Text("Clear List")
                                .font(.caption)
                                .padding(5)
                                .background(Color.red)
                                .foregroundColor(.white)
                                .cornerRadius(5)
                        }

                        // Clear Times Button
                        Button(action: {
                            estimatedTimes.removeAll()
                            Logger.shared.log("Cleared all estimated times.")
                            statusViewModel.currentStatus = "All estimated times cleared."
                        }) {
                            Text("Clear Times")
                                .font(.caption)
                                .padding(5)
                                .background(Color.orange)
                                .foregroundColor(.white)
                                .cornerRadius(5)
                        }
                    }

                    // Second row of buttons
                    HStack {
                        // Navigate to Saved Stores Button
                        Button(action: { showSavedStoresView = true }) {
                            Text("Saved Stores")
                                .font(.caption)
                                .padding(5)
                                .background(Color.gray)
                                .foregroundColor(.white)
                                .cornerRadius(5)
                        }
                        // Start Tracking Button
                        Button(action: {
                            // Set currentStops to the deliveries and show tracking view
                            currentStops = deliveries // Prepare stops to pass to TrackingView
                            showTrackingView = true
                        }) {
                            Text("Start Tracking")
                                .font(.caption)
                                .padding(5)
                                .background(Color.blue)
                                .foregroundColor(.white)
                                .cornerRadius(5)
                        }

                        // Button to navigate to StoredDataView
                        Button(action: { showStoredDataView = true }) {
                            Text("Stored Data")
                                .font(.caption)
                                .padding(5)
                                .background(Color.blue)
                                .foregroundColor(.white)
                                .cornerRadius(5)
                        }
                    }
                }

                // MARK: - Status Section
                if !statusViewModel.currentStatus.isEmpty {
                    Text(statusViewModel.currentStatus)
                        .font(.headline)
                        .padding()
                }

                // MARK: - Deliveries List
                List {
                    Section(header: Text("Deliveries")) {
                        ForEach(deliveries, id: \.objectID) { delivery in
                            VStack(alignment: .leading) {
                                Text("Store: \(delivery.storeName ?? "Unknown Store")")
                                Text("Address: \(delivery.address ?? "Unknown Address")")
                                Text("Cases: \(delivery.caseCount)")
                                if let estimatedInfo = estimatedTimes[delivery.address ?? ""] {
                                    Text("Expected Arrival: \(estimatedInfo.estimatedArrivalTime)")
                                    Text("Travel Time: \(estimatedInfo.travelTime)")
                                    Text("Service Time: \(estimatedInfo.serviceTime)")
                                } else {
                                    Text("Expected Time: No Data Available")
                                }
                                if delivery.isCompleted {
                                    Text("Status: Completed")
                                        .foregroundColor(.gray)
                                }
                            }
                        }
                        .onDelete(perform: deleteDelivery)
                        .onMove(perform: moveDelivery) // Enable reordering
                    }
                }
                .listStyle(PlainListStyle())
            }
            .navigationTitle("Add Stop")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                EditButton() // Add edit button for reordering
            }
            .sheet(isPresented: $showSavedStoresView) {
                SavedStoresView()
                    .environment(\.managedObjectContext, viewContext)
                    .environmentObject(statusViewModel) // Pass the environment object
            }
            .sheet(isPresented: $showStoredDataView) {
                StoredDataView()
                    .environment(\.managedObjectContext, viewContext)
                    .environmentObject(statusViewModel) // Pass the environment object
            }
            .navigationDestination(isPresented: $showTrackingView) {
                TrackingView(stops: currentStops)
                    .environmentObject(statusViewModel) // Pass the environment object
            }
            .onAppear {
                fetchDeliveries()
                loadSavedRouteNumbers()
            }
        }
    }

    // MARK: - Add Stop (Modified)
    private func addStop(storeName: String? = nil, address: String? = nil, caseCount: Int64? = nil) {
        let stopAddress = address ?? self.address
        let stopStoreName = storeName ?? self.storeName
        let stopCaseCount = caseCount ?? self.caseCount
        guard stopCaseCount > 0 else {
            statusViewModel.currentStatus = "Case count must be greater than zero."
            return
        }

        // Proceed to add the stop
        let newStop = DeliveryEntity(context: viewContext)
        newStop.storeName = stopStoreName
        newStop.address = stopAddress
        newStop.caseCount = stopCaseCount
        newStop.date = Date()
        newStop.isCompleted = false
        newStop.isRouteStop = true
        newStop.routeNumber = routeNumber  // Set the route number

        // Save context to persist the new stop
        do {
            try viewContext.save()
            DispatchQueue.main.async { // Ensure this runs on the main thread
                self.statusViewModel.currentStatus = "Added new stop: \(stopAddress)"
            }
            fetchDeliveries()  // Refresh deliveries
            resetForm()
        } catch {
            print("Error adding stop: \(error)")
            DispatchQueue.main.async { // Ensure this runs on the main thread
                self.statusViewModel.currentStatus = "Error adding stop: \(error.localizedDescription)"
            }
        }

        // Save the address to Saved Stores if not already saved
        saveAddressToSavedStores(storeName: stopStoreName, address: stopAddress)
    }

    // MARK: - Process Bulk Stops Input
    func processBulkStopsInput() {
        let lines = bulkStopsInput.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

        var errors: [String] = []

        // Check if number of lines is a multiple of 3
        guard lines.count % 3 == 0 else {
            errors.append("Incomplete stop information found in bulk input.")
            statusViewModel.currentStatus = errors.joined(separator: "\n")
            return
        }

        // Define a mapping from alternative names to canonical store names
        let storeAliases: [String: String] = [
            "einstein": "Einstein Bagels",
            "panera": "Panera",
            "panera bread": "Panera",
            "papa murphy’s": "Papa Murphy's",
            "papa murphy's": "Papa Murphy's"
            // Add more aliases as needed
        ]

        for i in stride(from: 0, to: lines.count, by: 3) {
            let tempStoreNameLine = lines[i]
            let tempAddressLine = lines[i+1]
            let tempCaseCountLine = lines[i+2]

            var tempStoreName = tempStoreNameLine.trimmingCharacters(in: .whitespacesAndNewlines)
            let tempAddress = tempAddressLine.trimmingCharacters(in: .whitespacesAndNewlines)
            let tempCaseCountStr = tempCaseCountLine.trimmingCharacters(in: .whitespacesAndNewlines)

            // Normalize tempStoreName by replacing curly apostrophes with straight ones and lowercasing
            let normalizedTempStoreName = tempStoreName.lowercased()
                .replacingOccurrences(of: "’", with: "'")
                .replacingOccurrences(of: "‘", with: "'")
                .trimmingCharacters(in: .whitespacesAndNewlines)

            // Map normalized store names to canonical store names
            if let canonicalStoreName = storeAliases[normalizedTempStoreName] {
                tempStoreName = canonicalStoreName // Use the canonical store name
            } else if let matchedStoreName = storeNames.first(where: {
                $0.lowercased()
                    .replacingOccurrences(of: "’", with: "'")
                    .replacingOccurrences(of: "‘", with: "'") == normalizedTempStoreName
            }) {
                tempStoreName = matchedStoreName // Use the standardized store name
            } else {
                // No match found, report error and skip this stop
                errors.append("Invalid store name: \(tempStoreName). Stop not added.")
                continue
            }

            // Parse case count
            if let tempCaseCount = Int64(tempCaseCountStr) {
                // Now we have storeName, address, and caseCount, so we add the stop
                addStop(storeName: tempStoreName, address: tempAddress, caseCount: tempCaseCount)
            } else {
                errors.append("Invalid case count: \(tempCaseCountStr). Stop not added.")
                continue
            }
        }

        // Display errors or success message
        if !errors.isEmpty {
            statusViewModel.currentStatus = errors.joined(separator: "\n")
        } else {
            statusViewModel.currentStatus = "Bulk stops added successfully."
        }

        // Clear the bulk input field after processing
        bulkStopsInput = ""

        // Refresh the deliveries list
        fetchDeliveries()
    }



    // MARK: - Load Saved Route Numbers (Fixed)
    private func loadSavedRouteNumbers() {
        let request = NSFetchRequest<NSDictionary>(entityName: "DeliveryEntity")
        request.propertiesToFetch = ["routeNumber"]
        request.returnsDistinctResults = true
        request.resultType = .dictionaryResultType

        do {
            let results = try viewContext.fetch(request)
            let routes = results.compactMap { $0["routeNumber"] as? String }
            savedRouteNumbers = routes

            // Ensure selectedSavedRoute is valid
            if !savedRouteNumbers.contains(selectedSavedRoute) {
                selectedSavedRoute = savedRouteNumbers.first ?? ""
            }
        } catch {
            print("Error loading saved route numbers: \(error)")
        }
    }

    // MARK: - Load Route
    private func loadRoute() {
        // Ensure routeNumber is not empty
        guard !routeNumber.isEmpty else {
            statusViewModel.currentStatus = "Please enter or select a route number."
            return
        }

        // Clear current deliveries
        let fetchRequest: NSFetchRequest<DeliveryEntity> = DeliveryEntity.fetchRequest()
        fetchRequest.predicate = NSPredicate(format: "isRouteStop == true")
        do {
            let currentRouteDeliveries = try viewContext.fetch(fetchRequest)
            for delivery in currentRouteDeliveries {
                delivery.isRouteStop = false
            }
            try viewContext.save()
        } catch {
            print("Error clearing current route deliveries: \(error)")
        }

        // Fetch deliveries with selected routeNumber
        let routeFetchRequest: NSFetchRequest<DeliveryEntity> = DeliveryEntity.fetchRequest()
        routeFetchRequest.predicate = NSPredicate(format: "routeNumber == %@", routeNumber)
        do {
            let routeDeliveries = try viewContext.fetch(routeFetchRequest)
            for delivery in routeDeliveries {
                delivery.isRouteStop = true
            }
            try viewContext.save()
            fetchDeliveries()
            statusViewModel.currentStatus = "Loaded route \(routeNumber)"
        } catch {
            print("Error loading route deliveries: \(error)")
            statusViewModel.currentStatus = "Error loading route \(routeNumber): \(error.localizedDescription)"
        }
    }

    // MARK: - Save Route
    private func saveRoute() {
        // Ensure routeNumber is not empty
        guard !routeNumber.isEmpty else {
            statusViewModel.currentStatus = "Please enter a route number to save."
            return
        }

        // For current deliveries with isRouteStop == true, set routeNumber
        let fetchRequest: NSFetchRequest<DeliveryEntity> = DeliveryEntity.fetchRequest()
        fetchRequest.predicate = NSPredicate(format: "isRouteStop == true")
        do {
            let currentRouteDeliveries = try viewContext.fetch(fetchRequest)
            for delivery in currentRouteDeliveries {
                delivery.routeNumber = routeNumber
            }
            try viewContext.save()
            loadSavedRouteNumbers()
            statusViewModel.currentStatus = "Saved current route as \(routeNumber)"
        } catch {
            print("Error saving route deliveries: \(error)")
            statusViewModel.currentStatus = "Error saving route \(routeNumber): \(error.localizedDescription)"
        }
    }

    // MARK: - Fetch Deliveries
    private func fetchDeliveries() {
        let request: NSFetchRequest<DeliveryEntity> = DeliveryEntity.fetchRequest()
        request.sortDescriptors = [NSSortDescriptor(keyPath: \DeliveryEntity.date, ascending: true)]
        request.predicate = NSPredicate(format: "isRouteStop == true")

        do {
            deliveries = try viewContext.fetch(request)
        } catch {
            print("Error fetching deliveries: \(error)")
        }
    }


    // MARK: - Move Delivery
    private func moveDelivery(from source: IndexSet, to destination: Int) {
        deliveries.move(fromOffsets: source, toOffset: destination)
        // Update the date to reflect the new order
        for (index, delivery) in deliveries.enumerated() {
            delivery.date = Date().addingTimeInterval(TimeInterval(index))
        }
        do {
            try viewContext.save()
        } catch {
            print("Error saving reordered deliveries: \(error)")
        }
    }

    // MARK: - Update Departure Time
    private func updateDepartureTime(quickSelectTime: String) {
        let now = Date()
        switch quickSelectTime {
        case "Now":
            departureTime = now.addingTimeInterval(60) // 1 minute from now
        case "5 minutes":
            departureTime = now.addingTimeInterval(5 * 60)
        case "10 minutes":
            departureTime = now.addingTimeInterval(10 * 60)
        case "15 minutes":
            departureTime = now.addingTimeInterval(15 * 60)
        case "30 minutes":
            departureTime = now.addingTimeInterval(30 * 60)
        case "1 hour":
            departureTime = now.addingTimeInterval(60 * 60)
        default:
            break
        }
    }

    // MARK: - Load Store Addresses
    private func loadStoreAddresses(storeName: String) {
        let request: NSFetchRequest<DeliveryEntity> = DeliveryEntity.fetchRequest()
        request.predicate = NSPredicate(format: "storeName == %@ AND isRouteStop == false", storeName) // Fetch only saved store addresses

        do {
            let stores = try viewContext.fetch(request)
            // Ensure addresses are unique and non-empty
            selectedStoreAddresses = Array(Set(stores.compactMap { $0.address }.filter { !$0.isEmpty }))
            isAddressDropdownVisible = !selectedStoreAddresses.isEmpty
            filterAddresses(query: "") // Populate all addresses as suggestions immediately
        } catch {
            selectedStoreAddresses = []
            isAddressDropdownVisible = false
            filteredAddresses = []
            print("Error loading store addresses: \(error)")
        }
    }

    // MARK: - Filter Addresses
    private func filterAddresses(query: String) {
        // Only show suggestions if the query matches the start of any saved address
        if query.isEmpty {
            filteredAddresses = [] // Clear suggestions when the field is empty
        } else {
            filteredAddresses = selectedStoreAddresses.filter { $0.localizedCaseInsensitiveCompare(query) == .orderedSame || $0.lowercased().hasPrefix(query.lowercased()) }
        }
    }



    // MARK: - Save Address to Saved Stores
    private func saveAddressToSavedStores(storeName: String, address: String) {
        let trimmedStoreName = storeName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)

        // Check if the store already exists in Saved Stores
        let savedStoresRequest: NSFetchRequest<DeliveryEntity> = DeliveryEntity.fetchRequest()
        savedStoresRequest.predicate = NSPredicate(
            format: "storeName ==[c] %@ AND address ==[c] %@ AND isRouteStop == false",
            trimmedStoreName,
            trimmedAddress
        )

        do {
            let existingStores = try viewContext.fetch(savedStoresRequest)
            if existingStores.isEmpty {
                // Save the store as a new Saved Store
                let newStore = DeliveryEntity(context: viewContext)
                newStore.storeName = trimmedStoreName // Use original casing
                newStore.address = trimmedAddress     // Use original casing
                newStore.caseCount = 0 // Initialize caseCount or set as needed
                newStore.date = Date()
                newStore.isCompleted = false
                newStore.isRouteStop = false

                try viewContext.save()
                Logger.shared.log("Saved new store: \(trimmedStoreName) at address: \(trimmedAddress)")
                DispatchQueue.main.async {
                    self.statusViewModel.currentStatus = "Saved new store: \(trimmedStoreName)"
                }
            } else {
                // Store already exists; no action needed
                Logger.shared.log("Store already exists: \(trimmedStoreName) at address: \(trimmedAddress). Not saving duplicate.")
            }
        } catch let error as NSError where error.code == 2067 { // Unique constraint violation
            print("Store already exists with unique constraint: \(error), \(error.userInfo)")
            DispatchQueue.main.async {
                self.statusViewModel.currentStatus = "Store already exists."
            }
        } catch {
            print("Error saving store: \(error)")
            DispatchQueue.main.async {
                self.statusViewModel.currentStatus = "Error saving store: \(error.localizedDescription)"
            }
        }
    }

    // MARK: - Reset Form
    private func resetForm() {
        storeName = "Wendy's"
        address = ""
        caseCount = 1 // Set to a default minimum of 1
        isAddressDropdownVisible = false
    }

    // MARK: - Clear Current List (Modified)
    private func clearCurrentList() {
        // Clear only the current stops for the night (route stops)
        let fetchRequest: NSFetchRequest<DeliveryEntity> = DeliveryEntity.fetchRequest()
        fetchRequest.predicate = NSPredicate(format: "isRouteStop == true")
        do {
            let currentRouteDeliveries = try viewContext.fetch(fetchRequest)
            for delivery in currentRouteDeliveries {
                delivery.isRouteStop = false
            }
            try viewContext.save()
            fetchDeliveries()
            print("Cleared current list of route stops.")
            statusViewModel.currentStatus = "Cleared current route stops."
        } catch {
            print("Error clearing current list: \(error)")
            statusViewModel.currentStatus = "Error clearing route stops: \(error.localizedDescription)"
        }
    }

    // MARK: - Delete Delivery (Modified)
    private func deleteDelivery(at offsets: IndexSet) {
        for index in offsets {
            let deliveryToUpdate = deliveries[index]
            deliveryToUpdate.isRouteStop = false  // Remove it from the current stop list
        }

        do {
            try viewContext.save()
            fetchDeliveries()  // Refresh deliveries
            statusViewModel.currentStatus = "Removed stop from current list."
        } catch {
            print("Error updating stop: \(error)")
            statusViewModel.currentStatus = "Error updating delivery: \(error.localizedDescription)"
        }
    }


    // MARK: - Save Store
    private func saveStore() {
        let storeAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let storeNameToSave = storeName.trimmingCharacters(in: .whitespacesAndNewlines)

        // Check if the store and address are already saved
        let request: NSFetchRequest<DeliveryEntity> = DeliveryEntity.fetchRequest()
        request.predicate = NSPredicate(
            format: "storeName ==[c] %@ AND address ==[c] %@ AND isRouteStop == false",
            storeNameToSave,
            storeAddress
        )

        do {
            let existingStores = try viewContext.fetch(request)
            if existingStores.isEmpty {
                let newStore = DeliveryEntity(context: viewContext)
                newStore.storeName = storeNameToSave // Use original casing
                newStore.address = storeAddress      // Use original casing
                newStore.caseCount = caseCount
                newStore.date = Date()
                newStore.isRouteStop = false  // This is not a route stop

                try viewContext.save()
                statusViewModel.currentStatus = "Saved new store: \(storeNameToSave)"
                resetForm()
            } else {
                statusViewModel.currentStatus = "Store already exists. Not saved again."
            }
        } catch {
            print("Error saving store: \(error)")
            statusViewModel.currentStatus = "Error saving store: \(error.localizedDescription)"
        }
    }
    
    // MARK: - Get Estimated Service Time
    private func getEstimatedServiceTime(for delivery: DeliveryEntity) -> TimeInterval {
        // Fetch all completed deliveries for the same address or store
        let addressPredicate = NSPredicate(format: "address == %@ AND isCompleted == true AND endTime != nil AND startTime != nil", delivery.address ?? "")
        let storeNamePredicate = NSPredicate(format: "storeName == %@ AND isCompleted == true AND endTime != nil AND startTime != nil", delivery.storeName ?? "")

        let request: NSFetchRequest<DeliveryEntity> = DeliveryEntity.fetchRequest()
        var deliveriesData: [DeliveryEntity] = []

        // Try to fetch data for the same address
        request.predicate = addressPredicate
        do {
            deliveriesData = try viewContext.fetch(request)
            if deliveriesData.count < 3 {
                // If insufficient data for the address, try to fetch data for the same store name
                request.predicate = storeNamePredicate
                deliveriesData = try viewContext.fetch(request)
            }
        } catch {
            Logger.shared.log("Error fetching deliveries: \(error.localizedDescription)")
        }

        // If we have data, decide whether to use average per case time or regression
        if !deliveriesData.isEmpty {
            // Prepare data
            var caseCounts: [Double] = []
            var serviceTimes: [Double] = []
            var perCaseTimes: [Double] = []

            for delivery in deliveriesData {
                if let startTime = delivery.startTime, let endTime = delivery.endTime {
                    let serviceTime = endTime.timeIntervalSince(startTime) / 60 // Convert to minutes
                    let caseCount = Double(delivery.caseCount)
                    caseCounts.append(caseCount)
                    serviceTimes.append(serviceTime)
                    if caseCount > 0 {
                        perCaseTimes.append(serviceTime / caseCount)
                    } else {
                        Logger.shared.log("Encountered zero caseCount for delivery at \(delivery.address ?? "unknown address")")
                    }
                }
            }

            if !perCaseTimes.isEmpty {
                // Use average per case time
                let averagePerCaseTime = perCaseTimes.reduce(0, +) / Double(perCaseTimes.count)
                let predictedServiceTime = averagePerCaseTime * Double(delivery.caseCount)
                return predictedServiceTime.isFinite ? predictedServiceTime * 60 : 15 * 60 // Ensure valid number
            } else {
                // Handle the case where perCaseTimes is empty
                Logger.shared.log("perCaseTimes is empty. Using default service time.")
                return 15 * 60 // Default to 15 minutes
            }
        }

        // If no data or serviceTimes is empty, use default estimated service time
        return 15 * 60
    }

    // MARK: - Linear Regression Without Intercept Helper
    private func linearRegressionWithoutIntercept(caseCounts: [Double], serviceTimes: [Double], inputCaseCount: Double) -> Double? {
        let n = Double(caseCounts.count)
        guard n > 1 else { return nil } // Need at least two data points

        let sumXY = zip(caseCounts, serviceTimes).map(*).reduce(0, +)
        let sumXSquare = caseCounts.map { $0 * $0 }.reduce(0, +)

        guard sumXSquare != 0 else { return nil }

        let slope = sumXY / sumXSquare

        // Predicted service time for the input case count
        let predictedServiceTime = slope * inputCaseCount
        return max(predictedServiceTime, 0) // Ensure it's non-negative
    }


    // MARK: - Linear Regression Helper
    private func linearRegression(caseCounts: [Double], serviceTimes: [Double], inputCaseCount: Double) -> Double? {
        let n = Double(caseCounts.count)
        guard n > 1 else { return nil } // Need at least two data points

        let sumX = caseCounts.reduce(0, +)
        let sumY = serviceTimes.reduce(0, +)
        let sumXY = zip(caseCounts, serviceTimes).map(*).reduce(0, +)
        let sumXSquare = caseCounts.map { $0 * $0 }.reduce(0, +)

        let numerator = n * sumXY - sumX * sumY
        let denominator = n * sumXSquare - sumX * sumX

        guard denominator != 0 else { return nil }

        let slope = numerator / denominator
        let intercept = (sumY - slope * sumX) / n

        // Predicted service time for the input case count
        let predictedServiceTime = slope * inputCaseCount + intercept
        return max(predictedServiceTime, 0) // Ensure it's non-negative
    }

    // MARK: - Generate Expected Times
    private func generateExpectedTimes() {
        // Clear existing estimated times to ensure fresh calculations
        estimatedTimes.removeAll()

        // Adjust departureTime to the next occurrence if it's in the past
        var previousArrivalTime = nextOccurrence(of: departureTime)
        print("Adjusted departure time: \(previousArrivalTime)")

        var previousAddress = "4895 geneva st, denver, co 80238" // headquartersAddress

        // Sort deliveries to process them in the correct order
        let sortedDeliveries = deliveries.sorted(by: { $0.date ?? Date() < $1.date ?? Date() })

        // Helper function to process deliveries sequentially
        func processNextDelivery(index: Int) {
            // Check if all deliveries have been processed
            if index >= sortedDeliveries.count {
                print("All estimated times have been generated.")
                statusViewModel.currentStatus = "All estimated times generated."
                return
            }

            let delivery = sortedDeliveries[index]
            guard let destination = delivery.address, !destination.isEmpty else {
                print("Skipping delivery at index \(index) due to invalid address.")
                // Proceed to the next delivery
                processNextDelivery(index: index + 1)
                return
            }

            let departureTimeForStop: Date = previousArrivalTime

            print("Processing delivery \(index + 1): \(destination) at \(departureTimeForStop).")

            getTravelTime(origin: previousAddress, destination: destination, dispatchTime: departureTimeForStop) { travelTime in
                DispatchQueue.main.async {
                    if let travelTime = travelTime {
                        let travelTimeInterval = self.parseTravelTime(travelTime)

                        // Calculate arrival time at the destination
                        let arrivalTime = departureTimeForStop.addingTimeInterval(travelTimeInterval)
                        let estimatedArrivalTimeStr = self.getArrivalTime(from: departureTimeForStop, timeInterval: travelTimeInterval)

                        // Estimate service time at the stop
                        let serviceTime: TimeInterval = self.getEstimatedServiceTime(for: delivery)
                        let estimatedServiceTimeStr = self.formatTimeInterval(serviceTime)
                        let travelTimeStr = self.formatTimeInterval(travelTimeInterval)

                        self.estimatedTimes[destination] = EstimatedStopInfo(
                            estimatedArrivalTime: estimatedArrivalTimeStr,
                            travelTime: travelTimeStr,
                            serviceTime: estimatedServiceTimeStr
                        )

                        print("Estimated arrival time for \(destination): \(estimatedArrivalTimeStr).")
                        statusViewModel.currentStatus = "Estimated arrival for \(destination): \(estimatedArrivalTimeStr)."

                        // For the next departure, add service time
                        let departureTimeFromCurrentStop = arrivalTime.addingTimeInterval(serviceTime)

                        // Update previousArrivalTime for the next delivery
                        previousArrivalTime = departureTimeFromCurrentStop
                    } else {
                        // Handle cases where travelTime is nil
                        self.estimatedTimes[destination] = EstimatedStopInfo(
                            estimatedArrivalTime: "No Data Available",
                            travelTime: "N/A",
                            serviceTime: "N/A"
                        )
                        print("Failed to get travel time for address: \(destination).")
                        statusViewModel.currentStatus = "Failed to get travel time for \(destination)."
                    }

                    // Update previousAddress for the next delivery
                    previousAddress = destination

                    // Proceed to the next delivery
                    processNextDelivery(index: index + 1)
                }
            }
        }

        // Start processing from the first delivery
        processNextDelivery(index: 0)
    }

    // MARK: - Next Occurrence of Time
    private func nextOccurrence(of time: Date) -> Date {
        let now = Date()
        var calendar = Calendar.current
        calendar.timeZone = TimeZone(identifier: "America/Denver")!

        let timeComponents = calendar.dateComponents([.hour, .minute, .second], from: time)
        let todayComponents = calendar.dateComponents([.year, .month, .day], from: now)

        var nextDateComponents = DateComponents()
        nextDateComponents.year = todayComponents.year
        nextDateComponents.month = todayComponents.month
        nextDateComponents.day = todayComponents.day
        nextDateComponents.hour = timeComponents.hour
        nextDateComponents.minute = timeComponents.minute
        nextDateComponents.second = timeComponents.second

        if let nextDate = calendar.date(from: nextDateComponents) {
            if nextDate < now {
                // Add one day if the time has already passed today
                if let adjustedDate = calendar.date(byAdding: .day, value: 1, to: nextDate) {
                    return adjustedDate
                }
            } else {
                return nextDate
            }
        }

        // Fallback to now in case of any errors
        return now
    }

    // MARK: - Get Arrival Time
    private func getArrivalTime(from departureTime: Date, timeInterval: TimeInterval) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "h:mm a"
        formatter.timeZone = TimeZone(identifier: "America/Denver")!  // Set to Denver time zone

        let arrivalTime = departureTime.addingTimeInterval(timeInterval)
        return formatter.string(from: arrivalTime)
    }

    // MARK: - Parse Travel Time
    private func parseTravelTime(_ travelTime: String) -> TimeInterval {
        let timeComponents = travelTime.components(separatedBy: CharacterSet.whitespaces)
        var totalSeconds: TimeInterval = 0

        var index = 0
        while index < timeComponents.count {
            if let value = Double(timeComponents[index]) {
                if index + 1 < timeComponents.count {
                    let unit = timeComponents[index + 1]
                    if unit.contains("hour") {
                        totalSeconds += value * 3600
                    } else if unit.contains("min") {
                        totalSeconds += value * 60
                    }
                    index += 2
                } else {
                    index += 1
                }
            } else {
                index += 1
            }
        }
        return totalSeconds
    }

    // MARK: - Format Time Interval
    private func formatTimeInterval(_ interval: TimeInterval) -> String {
        guard interval.isFinite else {
            return "N/A"
        }
        let minutes = Int(interval) / 60
        let seconds = Int(interval) % 60
        return "\(minutes) mins \(seconds) secs"
    }


    // MARK: - Get Travel Time
    private func getTravelTime(origin: String, destination: String, dispatchTime: Date, completion: @escaping (String?) -> Void) {
        guard let url = buildGoogleAPIURL(origin: origin, destination: destination, dispatchTime: dispatchTime) else {
            print("Invalid URL constructed.")
            completion(nil)
            return
        }

        print("Requesting travel time with URL: \(url)")

        let task = URLSession.shared.dataTask(with: url) { data, response, error in
            self.handleGoogleAPIResponse(data: data, error: error, completion: completion)
        }

        task.resume()
    }

    // Helper to construct the Google API URL
    private func buildGoogleAPIURL(origin: String, destination: String, dispatchTime: Date) -> URL? {
        let apiKey = "YOUR_GOOGLE_MAPS_API_KEY"  // Replace with your actual API key
        let departureTimestamp = Int(dispatchTime.timeIntervalSince1970)
        let encodedOrigin = origin.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let encodedDestination = destination.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""

        let urlStr = "https://maps.googleapis.com/maps/api/distancematrix/json?origins=\(encodedOrigin)&destinations=\(encodedDestination)&departure_time=\(departureTimestamp)&key=\(apiKey)"
        return URL(string: urlStr)
    }

    // Helper to handle the API response and parse the data
    private func handleGoogleAPIResponse(data: Data?, error: Error?, completion: @escaping (String?) -> Void) {
        if let error = error {
            print("Error fetching travel time: \(error.localizedDescription)")
            completion(nil)
            return
        }

        guard let data = data else {
            print("No data received from travel time request.")
            completion(nil)
            return
        }

        // Log the raw JSON response for debugging
        if let jsonString = String(data: data, encoding: .utf8) {
            print("Raw JSON response: \(jsonString)")
        }

        parseTravelTimeJSON(data: data, completion: completion)
    }

    // Helper to parse the JSON response and extract the travel time
    private func parseTravelTimeJSON(data: Data, completion: @escaping (String?) -> Void) {
        do {
            if let json = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] {
                if let errorMessage = json["error_message"] as? String {
                    print("API Error: \(errorMessage)")
                    completion(nil)
                    return
                }

                if let rows = json["rows"] as? [[String: Any]],
                   let elements = rows.first?["elements"] as? [[String: Any]],
                   let element = elements.first,
                   let status = element["status"] as? String {

                    if status == "OK",
                       let duration = element["duration_in_traffic"] as? [String: Any],
                       let travelTime = duration["text"] as? String {
                        print("Travel time received: \(travelTime)")
                        completion(travelTime)
                    } else if status == "ZERO_RESULTS" {
                        print("No route could be found between the origin and destination.")
                        completion(nil)
                    } else {
                        print("Status not OK: \(status)")
                        completion(nil)
                    }
                } else {
                    print("Unexpected JSON structure.")
                    completion(nil)
                }
            } else {
                print("Failed to parse JSON response.")
                completion(nil)
            }
        } catch {
            print("Error parsing JSON response: \(error.localizedDescription)")
            completion(nil)
        }
    }
}

// MARK: - TrackingView
struct TrackingView: View {
    @Environment(\.presentationMode) var presentationMode
    @Environment(\.managedObjectContext) private var viewContext
    @EnvironmentObject var statusViewModel: StatusViewModel

    // Use the singleton LocationManager
    @ObservedObject var locationManager = LocationManager.shared
    // We'll declare headquartersLocation as @State to update it after geocoding
    @State private var headquartersLocation: CLLocation?
    // Stops passed from AddStopView
    @State var stops: [DeliveryEntity]
    @State private var synthesizer = AVSpeechSynthesizer()

    
    // Tracking logic properties
    @State private var trackingStarted = false
    @State private var leftHeadquarters = false
    // Headquarters address
    let headquartersAddress = "4895 geneva st, denver, co 80238"
    //let headquartersAddress = "13183 maxwell pl, denver, co 80239"
    
    // Map properties (if needed)
    @State private var mapPosition: MapCameraPosition
    @State private var headquartersAnnotation: [MKPointAnnotation] = []
    @State private var stopAnnotations: [MKPointAnnotation] = []
    @State private var userAnnotation: MKPointAnnotation?
    
    // New variables to manage manual deliveries and timing
    @State private var currentDelivery: DeliveryEntity? = nil
    @State private var isManualDelivery: Bool = false
    @State private var currentTime: Date = Date()
    @State private var timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    
    // For tracking location accuracy and delays
    @State private var distanceChecks: Int = 0

    init(stops: [DeliveryEntity]) {
        self.stops = stops
        
        // Initialize map position centered at headquarters (if needed)
        _mapPosition = State(initialValue: .camera(
            MapCamera(centerCoordinate: CLLocationCoordinate2D(latitude: 39.7820, longitude: -104.8670), distance: 10000)
        ))
    }
    
    var body: some View {
        VStack {
            // Display current status from StatusViewModel
            if !statusViewModel.currentStatus.isEmpty {
                Text(statusViewModel.currentStatus)
                    .font(.headline)
                    .padding()
            }

            // Use ScrollView to allow the list to expand and prevent constraints
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(stops) { stop in
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Store: \(stop.storeName ?? "Unknown Store")")
                            Text("Address: \(stop.address ?? "Unknown Address")")
                            Text("Cases: \(stop.caseCount)")

                            if stop.isCompleted {
                                if let startTime = stop.startTime, let endTime = stop.endTime {
                                    let timeTaken = endTime.timeIntervalSince(startTime)
                                    Text("Time Taken: \(formatTimeInterval(timeTaken))")
                                }
                                Text("Status: Completed")
                                    .foregroundColor(.gray)
                            } else if let startTime = stop.startTime {
                                let timeSpent = currentTime.timeIntervalSince(startTime)
                                Text("Time at Stop: \(formatTimeInterval(timeSpent))")
                                    .foregroundColor(.blue)
                                HStack {
                                    Button(action: {
                                        manualStop(for: stop)
                                    }) {
                                        Text("Stop Delivery")
                                            .font(.caption)
                                            .padding(5)
                                            .background(Color.red)
                                            .foregroundColor(.white)
                                            .cornerRadius(5)
                                    }
                                }
                            } else {
                                HStack {
                                    Button(action: {
                                        manualStart(for: stop)
                                    }) {
                                        Text("Start Delivery")
                                            .font(.caption)
                                            .padding(5)
                                            .background(Color.green)
                                            .foregroundColor(.white)
                                            .cornerRadius(5)
                                    }
                                }
                            }
                        }
                        .padding()
                        .background(Color(.systemGray6))
                        .cornerRadius(8)
                        .padding(.horizontal)
                    }
                }
            }
            .onReceive(timer) { _ in
                currentTime = Date()
            }
            .onDisappear {
                timer.upstream.connect().cancel()
            }

            Button(action: {
                // Stop tracking and dismiss view
                trackingStarted = false
                leftHeadquarters = false
                locationManager.stopUpdating()
                presentationMode.wrappedValue.dismiss()
                statusViewModel.currentStatus = "Tracking stopped."
            }) {
                Text("Stop Tracking")
                    .font(.headline)
                    .padding()
                    .background(Color.red)
                    .foregroundColor(.white)
                    .cornerRadius(10)
            }
            .padding()

            Spacer()
        }
        .onAppear {
            startTracking()
        }
        .onReceive(locationManager.$currentLocation) { location in
            if trackingStarted, let location = location {
                checkProximity(to: location)
            }
        }
    }


    // MARK: - Start Tracking
    private func startTracking() {
        if trackingStarted {
            // If already tracking, do nothing
        } else {
            trackingStarted = true
            leftHeadquarters = false  // Reset when tracking starts
            locationManager.startUpdating()
            Logger.shared.log("Tracking started.")

            // Update the status to show waiting for departure from HQ
            statusViewModel.currentStatus = "Awaiting departure from headquarters: \(headquartersAddress)"

            // Geocode headquarters address
            geocodeAddress(headquartersAddress) { location in
                if let location = location {
                    DispatchQueue.main.async {
                        headquartersLocation = location
                        Logger.shared.log("Headquarters location obtained.")
                    }
                } else {
                    Logger.shared.log("Failed to get headquarters location.")
                    DispatchQueue.main.async {
                        statusViewModel.currentStatus = "Failed to get headquarters location."
                    }
                }
            }
        }
    }

    // MARK: - Check Proximity
    private func checkProximity(to location: CLLocation) {
        guard !stops.isEmpty else {
            updateStatus("No deliveries scheduled")
            return
        }

        if !leftHeadquarters {
            handleHeadquartersDeparture(location)
            return
        }

        if let currentDelivery = currentDelivery, !currentDelivery.isCompleted {
            checkCurrentDeliveryProximity(from: location)
        } else {
            checkNextStopProximity(from: location)
        }
    }

    // Helper method to handle departure from headquarters
    private func handleHeadquartersDeparture(_ location: CLLocation) {
        guard let hqLocation = headquartersLocation else {
            updateStatus("Headquarters location not available")
            return
        }

        let distanceFromHQ = location.distance(from: hqLocation) / 1609.34  // Convert to miles
        if distanceFromHQ > 0.5 {
            leftHeadquarters = true
            Logger.shared.log("Left headquarters. Now tracking arrival at next stop.")
            if let nextStop = stops.first(where: { !$0.isCompleted }) {
                updateStatus("Heading to: \(nextStop.storeName ?? "Unknown Store"), \(nextStop.address ?? "Unknown Address")")
            }
        } else {
            Logger.shared.log("Still near headquarters. Distance: \(distanceFromHQ) miles.")
            updateStatus("Awaiting departure from headquarters")
        }
    }

    // Helper method to check proximity to the next stop
    private func checkNextStopProximity(from location: CLLocation) {
        let sortedDeliveries = stops.filter { !$0.isCompleted }.sorted(by: { $0.date ?? Date() < $1.date ?? Date() })

        guard let nextDelivery = sortedDeliveries.first, let address = nextDelivery.address else {
            stopTracking()
            return
        }

        geocodeAddress(address) { destinationLocation in
            guard let destinationLocation = destinationLocation else { return }

            self.evaluateProximity(to: destinationLocation, for: nextDelivery, from: location)
        }
    }

    // Helper method to check proximity to the current delivery (manually started)
    private func checkCurrentDeliveryProximity(from location: CLLocation) {
        guard let delivery = currentDelivery, let address = delivery.address else {
            return
        }

        geocodeAddress(address) { destinationLocation in
            guard let destinationLocation = destinationLocation else { return }

            self.evaluateProximity(to: destinationLocation, for: delivery, from: location)
        }
    }

    // Evaluate proximity to a specific stop
    private func evaluateProximity(to destinationLocation: CLLocation, for delivery: DeliveryEntity, from location: CLLocation) {
        let distanceInMiles = location.distance(from: destinationLocation) / 1609.34

        if distanceInMiles <= 0.05 {
            if delivery.startTime == nil {
                delivery.startTime = Date()
                currentDelivery = delivery
                isManualDelivery = false
                Logger.shared.log("Arrived at \(delivery.address ?? "the store"). Timer started.")
                updateStatus("Arrived at \(delivery.storeName ?? "the store") - \(delivery.address ?? "Unknown Address")")
            }
        } else if let startTime = delivery.startTime, !isManualDelivery {
            let timeSpent = Date().timeIntervalSince(startTime)
            if shouldDepartStop(distanceInMiles: distanceInMiles, timeSpent: timeSpent) {
                completeDelivery(for: delivery)
            } else {
                updateStatus("At stop: \(delivery.storeName ?? "Unknown Store")")
            }
        } else {
            updateStatus("Heading to: \(delivery.storeName ?? "Unknown Store")")
        }
    }

    // Helper method to determine if it's time to leave the stop
    private func shouldDepartStop(distanceInMiles: Double, timeSpent: TimeInterval) -> Bool {
        // Consider the delivery completed if you've spent at least 5 minutes and moved away from the stop
        return timeSpent >= 300 && distanceInMiles > 0.1
    }

    // Helper method to complete delivery
    private func completeDelivery(for delivery: DeliveryEntity) {
        delivery.endTime = Date()
        delivery.isCompleted = true

        let timeTaken = delivery.endTime!.timeIntervalSince(delivery.startTime!)
        Logger.shared.log("Left \(delivery.address ?? "the store"). Time taken: \(timeTaken) seconds. Cases: \(delivery.caseCount)")

        if stops.contains(where: { !$0.isCompleted }) {
            if let nextStop = stops.first(where: { !$0.isCompleted }) {
                updateStatus("Heading to: \(nextStop.storeName ?? "Unknown Store"), \(nextStop.address ?? "Unknown Address")")
            }
        } else {
            stopTracking()
        }

        if currentDelivery == delivery {
            currentDelivery = nil
            isManualDelivery = false
        }

        saveDeliveryCompletion()
    }

    // Update the current status
    private func updateStatus(_ status: String) {
        statusViewModel.currentStatus = status
    }

    // Stop tracking deliveries
    private func stopTracking() {
        trackingStarted = false
        locationManager.stopUpdating()
        Logger.shared.log("All deliveries completed. Tracking stopped.")
        updateStatus("All deliveries completed")
    }

    // Save the delivery completion
    private func saveDeliveryCompletion() {
        do {
            try viewContext.save()
            Logger.shared.log("Saved delivery completion.")
        } catch {
            Logger.shared.log("Error saving delivery completion: \(error.localizedDescription)")
            updateStatus("Error saving delivery completion.")
        }
    }

    // MARK: - Manual Start
    private func manualStart(for delivery: DeliveryEntity) {
        guard delivery.startTime == nil else {
            statusViewModel.currentStatus = "Delivery already started."
            return
        }
        
        delivery.startTime = Date()
        statusViewModel.currentStatus = "Manually started delivery for \(delivery.storeName ?? "the store")"
        speak(text: "Manually started delivery for \(delivery.storeName ?? "the store").")
        
        currentDelivery = delivery
        isManualDelivery = true
        
        do {
            try viewContext.save()
        } catch {
            statusViewModel.currentStatus = "Error saving manual start."
        }
    }

    // MARK: - Manual Stop
    private func manualStop(for delivery: DeliveryEntity) {
        guard let startTime = delivery.startTime else {
            statusViewModel.currentStatus = "Delivery has not been started."
            return
        }

        let currentTime = Date()
        let timeTaken = currentTime.timeIntervalSince(startTime)
        
        delivery.endTime = currentTime
        delivery.isCompleted = true
        
        if currentDelivery == delivery {
            currentDelivery = nil
            isManualDelivery = false
        }
        
        statusViewModel.currentStatus = "Manually stopped delivery for \(delivery.storeName ?? "the store"). Time taken: \(formatTimeInterval(timeTaken))."
        speak(text: "Leaving \(delivery.storeName ?? "the store").")
        
        do {
            try viewContext.save()
        } catch {
            statusViewModel.currentStatus = "Error saving manual stop."
        }
    }

    // MARK: - Delete Stop
    private func deleteStop(at offsets: IndexSet) {
        for index in offsets {
            let stopToDelete = stops[index]
            viewContext.delete(stopToDelete)
        }

        do {
            try viewContext.save()
            statusViewModel.currentStatus = "Deleted selected delivery."
        } catch {
            statusViewModel.currentStatus = "Error deleting delivery: \(error.localizedDescription)"
        }
    }

    // Format time interval for display
    private func formatTimeInterval(_ interval: TimeInterval) -> String {
        let minutes = Int(interval) / 60
        let seconds = Int(interval) % 60
        return "\(minutes) mins \(seconds) secs"
    }
    
    // Function for speech synthesis
    private func speak(text: String) {
        let utterance = AVSpeechUtterance(string: text)
        // Attempt to use "en-GB" voice if available
        if let voice = AVSpeechSynthesisVoice(language: "en-GB") {
            utterance.voice = voice
        } else {
            // Fallback to default system voice
            utterance.voice = AVSpeechSynthesisVoice(language: AVSpeechSynthesisVoice.currentLanguageCode())
        }
        utterance.volume = 1.0  // Max volume within the app's control
        synthesizer.speak(utterance)
    }
    
    // MARK: - Geocode Address with Caching
    private func geocodeAddress(_ address: String, completion: @escaping (CLLocation?) -> Void) {
        let normalizedAddress = address.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        
        // Check cache first
        if let cachedLocation = GeocodingCache.shared.getLocation(for: normalizedAddress) {
            completion(cachedLocation)
            return
        }
        
        let geocoder = CLGeocoder()
        geocoder.geocodeAddressString(address) { placemarks, error in
            if let error = error {
                Logger.shared.log("Geocoding error: \(error.localizedDescription)")
                completion(nil)
                return
            }
            if let location = placemarks?.first?.location {
                // Cache the result
                GeocodingCache.shared.setLocation(location, for: normalizedAddress)
                completion(location)
            } else {
                Logger.shared.log("No location found for address: \(address)")
                completion(nil)
            }
        }
    }
}

// Extension to convert CLAuthorizationStatus to string
extension CLAuthorizationStatus {
    var stringValue: String {
        switch self {
        case .notDetermined:
            return "Not Determined"
        case .restricted:
            return "Restricted"
        case .denied:
            return "Denied"
        case .authorizedAlways:
            return "Authorized Always"
        case .authorizedWhenInUse:
            return "Authorized When In Use"
        @unknown default:
            return "Unknown"
        }
    }
}

// MARK: - MapPinView
struct MapPinView: View {
    var annotation: CustomAnnotation

    var body: some View {
        VStack {
            Image(systemName: annotation.title == "You" ? "person.circle.fill" : "mappin.circle.fill")
                .foregroundStyle(annotation.title == "You" ? .blue : .red)
                .font(.title)
            Text(annotation.title ?? "")
                .font(.caption)
        }
    }
}

// CustomAnnotation struct
struct CustomAnnotation: Identifiable {
    let id = UUID()
    let coordinate: CLLocationCoordinate2D
    let title: String?
}

// MARK: - StoredDataView
struct StoredDataView: View {
    @Environment(\.managedObjectContext) private var viewContext
    @EnvironmentObject var statusViewModel: StatusViewModel
    
    @FetchRequest(
        sortDescriptors: [NSSortDescriptor(keyPath: \DeliveryEntity.address, ascending: true)],
        predicate: NSPredicate(format: "isCompleted == true"),
        animation: .default
    )
    private var completedDeliveries: FetchedResults<DeliveryEntity>

    @State private var selectedStoreName: String = "All"
    private var storeNames: [String] {
        let names = completedDeliveries.map { $0.storeName ?? "Unknown Store" }
        return Array(Set(names)).sorted()
    }

    private var filteredDeliveries: [DeliveryEntity] {
        if selectedStoreName == "All" {
            return completedDeliveries.map { $0 }
        } else {
            return completedDeliveries.filter { $0.storeName == selectedStoreName }
        }
    }

    var body: some View {
        VStack {
            Text("Stored Data").font(.largeTitle).padding()

            Picker("Select Store", selection: $selectedStoreName) {
                Text("All").tag("All")
                ForEach(storeNames, id: \.self) { name in
                    Text(name).tag(name)
                }
            }
            .pickerStyle(MenuPickerStyle())
            .padding()

            List {
                ForEach(filteredDeliveries) { delivery in
                    VStack(alignment: .leading) {
                        Text("Store: \(delivery.storeName ?? "Unknown Store")")
                        Text("Address: \(delivery.address ?? "Unknown Address")")
                        Text("Cases: \(delivery.caseCount)")
                        if let startTime = delivery.startTime, let endTime = delivery.endTime {
                            let timeTaken = endTime.timeIntervalSince(startTime)
                            Text("Time Taken: \(formatTimeInterval(timeTaken))")
                        } else {
                            Text("Time Taken: N/A")
                        }
                    }
                }
                .onDelete(perform: deleteDelivery) // Enable swipe-to-delete
            }
        }
        .onAppear {
            statusViewModel.currentStatus = "Viewing stored data."
        }
    }

    // MARK: - Delete Delivery
    private func deleteDelivery(at offsets: IndexSet) {
        for index in offsets {
            let deliveryToDelete = filteredDeliveries[index]
            viewContext.delete(deliveryToDelete)
        }

        do {
            try viewContext.save()
            statusViewModel.currentStatus = "Deleted selected delivery."
        } catch {
            print("Error deleting delivery: \(error)")
            statusViewModel.currentStatus = "Error deleting delivery: \(error.localizedDescription)"
        }
    }

    private func formatTimeInterval(_ interval: TimeInterval) -> String {
        let minutes = Int(interval) / 60
        let seconds = Int(interval) % 60
        return "\(minutes) mins \(seconds) secs"
    }
}

// MARK: - SavedStoresView
struct SavedStoresView: View {
    @Environment(\.managedObjectContext) private var viewContext
    @EnvironmentObject var statusViewModel: StatusViewModel
    
    @FetchRequest(
        sortDescriptors: [NSSortDescriptor(keyPath: \DeliveryEntity.storeName, ascending: true)],
        predicate: NSPredicate(format: "isRouteStop == false"),
        animation: .default
    )
    private var savedStores: FetchedResults<DeliveryEntity>

    @State private var selectedStoreName: String = "All"
    @State private var completedDeliveryCounts: [String: Int] = [:] // Track completed deliveries

    private var storeNames: [String] {
        let names = savedStores.map { $0.storeName ?? "Unknown Store" }
        return Array(Set(names)).sorted()
    }

    private var filteredStores: [DeliveryEntity] {
        if selectedStoreName == "All" {
            return savedStores.map { $0 }
        } else {
            return savedStores.filter { $0.storeName == selectedStoreName }
        }
    }

    var body: some View {
        VStack {
            Text("Saved Stores").font(.largeTitle).padding()

            Picker("Select Store", selection: $selectedStoreName) {
                Text("All").tag("All")
                ForEach(storeNames, id: \.self) { name in
                    Text(name).tag(name)
                }
            }
            .pickerStyle(MenuPickerStyle())
            .padding()

            List {
                ForEach(filteredStores) { store in
                    VStack(alignment: .leading) {
                        Text("Store: \(store.storeName ?? "Unknown Store")")
                        Text("Address: \(store.address ?? "Unknown Address")")
                        Text("Completed Deliveries: \(completedDeliveryCounts[store.address ?? ""] ?? 0)")
                    }
                }
                .onDelete(perform: deleteStore)
            }
        }
        .navigationTitle("Saved Stores")
        .onAppear {
            computeCompletedDeliveryCounts()
        }
    }

    // MARK: - Compute Completed Delivery Counts
    private func computeCompletedDeliveryCounts() {
        var counts: [String: Int] = [:]
        for store in savedStores {
            let address = store.address ?? ""
            let request: NSFetchRequest<DeliveryEntity> = DeliveryEntity.fetchRequest()
            request.predicate = NSPredicate(format: "address == %@ AND isCompleted == true", address)
            do {
                let deliveries = try viewContext.fetch(request)
                counts[address] = deliveries.count
            } catch {
                print("Error fetching deliveries for address \(address): \(error)")
            }
        }
        completedDeliveryCounts = counts
    }

    // MARK: - Delete Store
    private func deleteStore(at offsets: IndexSet) {
        for index in offsets {
            let storeToDelete = filteredStores[index]
            viewContext.delete(storeToDelete)
        }

        do {
            try viewContext.save()
        } catch {
            print("Error deleting store: \(error)")
        }
    }
}

// MARK: - LocationManager Class
class LocationManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = LocationManager() // Singleton instance

    @Published var currentLocation: CLLocation?
    @Published var authorizationStatus: CLAuthorizationStatus?

    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest

        // Enable background location updates
        manager.allowsBackgroundLocationUpdates = true
        manager.pausesLocationUpdatesAutomatically = false

        // Request authorization for always-on location tracking
        manager.requestAlwaysAuthorization()
    }

    func startUpdating() {
        manager.startUpdatingLocation()
    }

    func stopUpdating() {
        manager.stopUpdatingLocation()
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        self.authorizationStatus = manager.authorizationStatus
        if authorizationStatus == .authorizedAlways || authorizationStatus == .authorizedWhenInUse {
            manager.startUpdatingLocation()
        } else {
            // Handle denied or restricted authorization
            print("Location authorization denied or restricted.")
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        currentLocation = locations.last
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        print("Location Manager failed with error: \(error)")
    }
}


// MARK: - Logger Class
class Logger {
    static let shared = Logger()

    private let fileURL: URL

    private init() {
        let filePath = "/Users/satoshi/Documents/debug_log.txt"
        self.fileURL = URL(fileURLWithPath: filePath)

        // Set up the log file without interfering with Xcode logging
        setupFileLogging()
    }

    // Log only to the file without modifying Xcode's stdout and stderr
    private func setupFileLogging() {
        if FileHandle(forWritingAtPath: fileURL.path) != nil {
            log("Logging system initialized.")
        }
    }

    // Log the message to the file
    func log(_ message: String) {
        let timestamp = DateFormatter.localizedString(from: Date(), dateStyle: .short, timeStyle: .long)
        let logMessage = "[\(timestamp)] \(message)\n"

        // Write to the file
        if let data = logMessage.data(using: .utf8) {
            if let fileHandle = try? FileHandle(forWritingTo: fileURL) {
                fileHandle.seekToEndOfFile()
                fileHandle.write(data)
                fileHandle.closeFile()
            } else {
                try? data.write(to: fileURL, options: .atomic)
            }
        }
    }

    // Clear the log file
    func clearLogFile() {
        try? "".write(to: fileURL, atomically: true, encoding: .utf8)
    }

    // Get the path to the log file (for debugging or inspection)
    func logFilePath() -> String {
        return fileURL.path
    }
}

// MARK: - Preview
struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView().environment(\.managedObjectContext, PersistenceController.preview.container.viewContext)
    }
}

