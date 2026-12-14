# Locator expiry

People read **LaconIQ Corridor**.

`ReferenceStore.save` in `Sources/LaconiqCore/Persistence/ReferenceStore.swift` removes a locator whose `isExpired` is true. After the incoming locators are merged into the session map, the save keeps the rest with:

`mergedLocators = mergedLocators.filter { !$0.value.isExpired }`

The comment above that statement is `1. Purge expired locators`. Each value in the map is an `ElementLocator`. `ElementLocator.isExpired` in `Sources/LaconiqCore/Driver/DriverTypes.swift` is:

`Date().timeIntervalSince1970 > expiresAt`

The clock is `Date().timeIntervalSince1970`, read when the filter evaluates `isExpired`. The field is that locator's `expiresAt`. The locator is expired when the clock is greater than `expiresAt`. When `expiresAt` equals the clock, the locator stays in the map.
