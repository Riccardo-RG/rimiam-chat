# Phone country selector

Country and territory calling codes are extracted from the territory identifiers and countryCode attributes in Google's [libphonenumber metadata v9.0.17](https://github.com/google/libphonenumber/blob/v9.0.17/resources/PhoneNumberMetadata.xml). Copyright 2009 The Libphonenumber Authors. Distributed under the [Apache License 2.0](LICENSE-libphonenumber.txt). Country labels are the Italian and English region display names provided by Node.js Intl.DisplayNames. The selector omits non-geographic entries and accepts international numbers with a manually supplied prefix.

The source used by Web is `src/shared/phone-countries.json`. The mobile catalog sync copies it to the Flutter assets.
