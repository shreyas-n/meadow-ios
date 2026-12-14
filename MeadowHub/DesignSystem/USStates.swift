//
//  USStates.swift
//  MeadowHub
//
//  Same list as meadow-web's utils/us-states.ts.
//

struct USState: Hashable, Sendable {
    let name: String
    let code: String

    static let all: [USState] = [
        USState(name: "Alabama", code: "AL"),
        USState(name: "Alaska", code: "AK"),
        USState(name: "Arizona", code: "AZ"),
        USState(name: "Arkansas", code: "AR"),
        USState(name: "California", code: "CA"),
        USState(name: "Colorado", code: "CO"),
        USState(name: "Connecticut", code: "CT"),
        USState(name: "Delaware", code: "DE"),
        USState(name: "District of Columbia", code: "DC"),
        USState(name: "Florida", code: "FL"),
        USState(name: "Georgia", code: "GA"),
        USState(name: "Hawaii", code: "HI"),
        USState(name: "Idaho", code: "ID"),
        USState(name: "Illinois", code: "IL"),
        USState(name: "Indiana", code: "IN"),
        USState(name: "Iowa", code: "IA"),
        USState(name: "Kansas", code: "KS"),
        USState(name: "Kentucky", code: "KY"),
        USState(name: "Louisiana", code: "LA"),
        USState(name: "Maine", code: "ME"),
        USState(name: "Maryland", code: "MD"),
        USState(name: "Massachusetts", code: "MA"),
        USState(name: "Michigan", code: "MI"),
        USState(name: "Minnesota", code: "MN"),
        USState(name: "Mississippi", code: "MS"),
        USState(name: "Missouri", code: "MO"),
        USState(name: "Montana", code: "MT"),
        USState(name: "Nebraska", code: "NE"),
        USState(name: "Nevada", code: "NV"),
        USState(name: "New Hampshire", code: "NH"),
        USState(name: "New Jersey", code: "NJ"),
        USState(name: "New Mexico", code: "NM"),
        USState(name: "New York", code: "NY"),
        USState(name: "North Carolina", code: "NC"),
        USState(name: "North Dakota", code: "ND"),
        USState(name: "Ohio", code: "OH"),
        USState(name: "Oklahoma", code: "OK"),
        USState(name: "Oregon", code: "OR"),
        USState(name: "Pennsylvania", code: "PA"),
        USState(name: "Rhode Island", code: "RI"),
        USState(name: "South Carolina", code: "SC"),
        USState(name: "South Dakota", code: "SD"),
        USState(name: "Tennessee", code: "TN"),
        USState(name: "Texas", code: "TX"),
        USState(name: "Utah", code: "UT"),
        USState(name: "Vermont", code: "VT"),
        USState(name: "Virginia", code: "VA"),
        USState(name: "Washington", code: "WA"),
        USState(name: "West Virginia", code: "WV"),
        USState(name: "Wisconsin", code: "WI"),
        USState(name: "Wyoming", code: "WY"),
    ]
}
