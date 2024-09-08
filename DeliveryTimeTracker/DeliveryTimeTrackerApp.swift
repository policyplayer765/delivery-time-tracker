//
//  DeliveryTimeTrackerApp.swift
//  DeliveryTimeTracker
//
//  Created by Satoshi on 9/8/24.
//

import SwiftUI

@main
struct DeliveryTimeTrackerApp: App {
    let persistenceController = PersistenceController.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(\.managedObjectContext, persistenceController.container.viewContext)
        }
    }
}
