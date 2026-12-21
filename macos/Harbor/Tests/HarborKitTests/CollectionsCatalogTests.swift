import Testing
@testable import HarborKit

struct CollectionsCatalogTests {
    @Test func theMacsCatalogIsAllHere() {
        #expect(collectionsCatalog.count == 125)
        #expect(collectionsCatalog.first == CatalogCollection(id: 10, name: "Star Wars", cats: ["Sagas", "Sci-Fi"]))
        #expect(collectionsCatalog.last == CatalogCollection(id: 0, name: "The Princess Diaries", cats: ["Comedy"]))
        #expect(collectionCategories == ["Sagas", "Superheroes", "Action", "Adventure", "Sci-Fi", "Fantasy", "Animation", "Horror", "Comedy", "Crime"])
    }

    @Test func everyCollectionIsInACategoryTheMacLists() {
        for c in collectionsCatalog {
            #expect(!c.cats.isEmpty, "\(c.name)")
            #expect(c.cats.allSatisfy(collectionCategories.contains), "\(c.name)")
        }
    }

    @Test func aTmdbIdIsUsedOnce() {
        let ids = collectionsCatalog.map(\.id).filter { $0 != 0 }
        #expect(Set(ids).count == ids.count)
    }
}
