//
//  DeliveryEntity+CoreDataProperties.swift
//  DeliveryTimeTrackerV2
//
//  Created by Satoshi on 9/7/24.
//
//

import Foundation
import CoreData


extension DeliveryEntity {

    @nonobjc public class func fetchRequest() -> NSFetchRequest<DeliveryEntity> {
        return NSFetchRequest<DeliveryEntity>(entityName: "DeliveryEntity")
    }

    @NSManaged public var storeName: String?
    @NSManaged public var address: String?
    @NSManaged public var caseCount: Int64
    @NSManaged public var deliveryTime: Double
    @NSManaged public var date: Date?

}

extension DeliveryEntity : Identifiable {

}
