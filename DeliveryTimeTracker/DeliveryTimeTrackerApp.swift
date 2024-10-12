//
//  DeliveryTimeTrackerV2App.swift
//  DeliveryTimeTrackerV2
//
//  Created by Satoshi on 9/7/24.
//

import SwiftUI

@main
struct DeliveryTimeTrackerV2App: App {
    let persistenceController = PersistenceController.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(\.managedObjectContext, persistenceController.container.viewContext)
        }
    }
}
