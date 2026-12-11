#if DEBUG
import Foundation
import SwiftUI
import AVFoundation
import ImageIO
import UniformTypeIdentifiers
import PodcastCore
import PodcastStore
import PodcastPlayback

/// Debug-only sample library for App Store screenshots. Launch with `-AkroasiSampleLibrary YES`.
///
/// Every show, person, episode, chapter, transcript and artwork here is fictional. A local URL protocol
/// answers the app's own requests (feeds, artwork, chapters, transcripts and the Apple directory search),
/// so the real code paths run while nothing leaves the device. The library is kept in memory only, so a
/// real library on the same device is never touched. Content is Greek when the device language is Greek.
enum SampleLibrary {
    static let host = "samples.akroasi.test"
    static var isActive: Bool { UserDefaults.standard.bool(forKey: "AkroasiSampleLibrary") }
    static var greek: Bool { Locale.current.language.languageCode?.identifier == "el" }

    static func install() {
        PrivacyHTTPClient.extraProtocolClasses = [SampleServer.self]
    }

    // MARK: Seeding

    @MainActor
    static func seed(_ model: AppModel) async {
        SampleArt.renderAll()
        let catalogue = SampleCatalogue.current
        for show in catalogue.followed {
            _ = try? await model.subscribe(to: "https://\(host)/feeds/\(show.id).xml")
        }
        let store = model.store
        let now = Date()
        func episode(_ show: String, _ n: Int) -> Episode? { store.episode(key: SampleCatalogue.episodeKey(show: show, n: n)) }

        // Played history, so the library looks lived in.
        for show in catalogue.followed { for n in 3..<show.episodes.count { episode(show.id, n)?.isPlayed = true } }

        // Continue listening: the featured episode last, so it is the one in the player.
        let silence = await SampleAudio.silenceFileName()
        let inProgress: [(String, Int, Double, Double)] = [
            ("quiet-orbit", 0, 0.22, -7200), ("island-stories", 1, 0.61, -3600), ("signal-garden", 0, 0, 0)
        ]
        for (show, n, fraction, offset) in inProgress {
            guard let ep = episode(show, n) else { continue }
            ep.position = show == "signal-garden" ? SampleCatalogue.featuredPosition : ep.duration * fraction
            ep.lastPlayedAt = now.addingTimeInterval(offset)
            if let silence { ep.localFileName = silence; ep.downloadState = .downloaded }
        }
        // Up Next.
        for (show, n) in [("open-source-hour", 0), ("salt-and-thyme", 0), ("old-maps", 1)] {
            if let ep = episode(show, n) { store.enqueue(ep) }
        }
        // Favourites, for Library, the widgets and the Watch.
        for id in ["signal-garden", "island-stories", "quiet-orbit", "salt-and-thyme"] {
            if let show = store.allShows().first(where: { $0.feedURLString.contains("/\(id).xml") }) { show.isFavourite = true }
        }
        // One finished download for the Downloads list.
        if let ep = episode("night-ferry", 0), let silence { ep.localFileName = silence; ep.downloadState = .downloaded }
        try? store.context.save()
        model.libraryVersion += 1
        if let featured = episode("signal-garden", 0) { model.player.restore(featured) }
    }
}

// MARK: - Catalogue

struct SampleShow {
    var id: String
    var title: String
    var author: String
    var summary: String
    var category: String
    var colors: (UInt32, UInt32)
    var symbol: String
    var episodes: [String]
    var episodeCount: Int
    var followed = true
}

struct SampleCatalogue {
    var followed: [SampleShow]
    var directoryOnly: [SampleShow]
    var featuredChapters: [String]
    var transcript: [(String, String)]
    var hosts: [String]
    var recipients: [(String, Int)]
    var support: String
    var all: [SampleShow] { followed + directoryOnly }

    static let featuredPosition: Double = 14 * 60 + 12
    static let featuredDuration: Double = 52 * 60 + 34

    static var current: SampleCatalogue { SampleLibrary.greek ? greek : english }
    static func show(_ id: String) -> SampleShow? { current.all.first { $0.id == id } }
    static func episodeKey(show: String, n: Int) -> String {
        "https://\(SampleLibrary.host)/feeds/\(show).xml|\(show)-\(n)"
    }

    static let english = SampleCatalogue(
        followed: [
            SampleShow(id: "signal-garden", title: "Signal Garden", author: "Theo Lindqvist & Ama Boateng",
                       summary: "Two friends on the open web, privacy and the tools we choose.", category: "Technology",
                       colors: (0x0B7285, 0x0B2A3C), symbol: "antenna.radiowaves.left.and.right",
                       episodes: ["Owning your feed", "Why your phone talks so much", "A small web for small groups", "Passwords, finally explained", "The quiet internet"], episodeCount: 148),
            SampleShow(id: "open-source-hour", title: "Open Source Hour", author: "Ravi Sandoval",
                       summary: "Conversations with the people who keep free software going.", category: "Technology",
                       colors: (0x364FC7, 0x1B1F4B), symbol: "chevron.left.forwardslash.chevron.right",
                       episodes: ["Maintainers on holiday", "The first pull request", "Licences without the lawyers", "Funding the commons"], episodeCount: 87),
            SampleShow(id: "island-stories", title: "Island Stories", author: "Ione Marlow",
                       summary: "Tales of islands, harbours and the people who lived by the sea.", category: "History",
                       colors: (0xE8A15A, 0x8A3B12), symbol: "building.columns",
                       episodes: ["The lighthouse keeper's ledger", "Sponge divers of the south", "When the ferry stopped", "A harbour in winter"], episodeCount: 63),
            SampleShow(id: "old-maps", title: "Old Maps", author: "Hester Gale",
                       summary: "Every map tells a story. We read them one at a time.", category: "History",
                       colors: (0xB08968, 0x4A3221), symbol: "map",
                       episodes: ["Coastlines drawn from memory", "The island that never was", "Charts for sailors", "Streets that moved"], episodeCount: 41),
            SampleShow(id: "quiet-orbit", title: "Quiet Orbit", author: "Dr Nell Achebe",
                       summary: "Space science, slowly and clearly.", category: "Science",
                       colors: (0x5F3DC4, 0x150B33), symbol: "moon.stars",
                       episodes: ["Why the Moon drifts away", "Listening to comets", "A year on Mars, in sols", "The colour of starlight"], episodeCount: 112),
            SampleShow(id: "salt-and-thyme", title: "Salt & Thyme", author: "Marisol Vega",
                       summary: "Home cooking from small kitchens around the Mediterranean.", category: "Arts",
                       colors: (0x82A33D, 0x2F4A12), symbol: "fork.knife",
                       episodes: ["Bread without a recipe", "Ten things to do with lemons", "Slow beans", "A picnic for the ferry"], episodeCount: 76),
            SampleShow(id: "morning-dispatch", title: "Morning Dispatch", author: "The Dispatch Desk",
                       summary: "The day's stories in twenty minutes, every weekday.", category: "News",
                       colors: (0xE03131, 0x5C0B0B), symbol: "newspaper",
                       episodes: ["Monday: what to watch this week", "Friday: the week in review", "Thursday: energy and prices", "Wednesday: elections abroad"], episodeCount: 530),
            SampleShow(id: "night-ferry", title: "Night Ferry Tales", author: "Corin Hale",
                       summary: "Short stories for the long crossing.", category: "Fiction",
                       colors: (0x1C3D6E, 0x070F1F), symbol: "ferry",
                       episodes: ["The passenger in cabin nine", "Fog over the strait", "The stowaway's song", "Last boat home"], episodeCount: 34),
            SampleShow(id: "small-steps", title: "Small Steps", author: "Priya Raman",
                       summary: "Gentle habits for a healthier week.", category: "Health & Fitness",
                       colors: (0x20C997, 0x0B4A3A), symbol: "figure.walk",
                       episodes: ["Walking meetings", "Sleep, honestly", "Stretching at your desk", "Cooking for one"], episodeCount: 58),
            SampleShow(id: "touchline", title: "The Touchline", author: "Jonah Pike",
                       summary: "Grassroots football, from the people on the sidelines.", category: "Sports",
                       colors: (0x2B8A3E, 0x0B2E14), symbol: "sportscourt",
                       episodes: ["The volunteer referee", "Muddy boots season", "Cup run dreams", "Training in the dark"], episodeCount: 95),
        ],
        directoryOnly: [
            SampleShow(id: "harbour-stories", title: "Harbour Stories", author: "Wren Calloway", summary: "", category: "History", colors: (0x1098AD, 0x0B3A44), symbol: "sailboat", episodes: [], episodeCount: 120, followed: false),
            SampleShow(id: "stories-from-the-stacks", title: "Stories from the Stacks", author: "The Lantern Library", summary: "", category: "Books", colors: (0xC2255C, 0x4A0B22), symbol: "books.vertical", episodes: [], episodeCount: 210, followed: false),
            SampleShow(id: "small-town-stories", title: "Small Town Stories", author: "Ada Finch", summary: "", category: "Society & Culture", colors: (0xF08C00, 0x5C3600), symbol: "house", episodes: [], episodeCount: 64, followed: false),
            SampleShow(id: "stories-at-sea", title: "Stories at Sea", author: "Captain Lior Ben-Ami", summary: "", category: "History", colors: (0x1971C2, 0x0B2647), symbol: "water.waves", episodes: [], episodeCount: 39, followed: false),
            SampleShow(id: "kitchen-table-stories", title: "Kitchen Table Stories", author: "Noor & Elsie", summary: "", category: "Arts", colors: (0xE8590C, 0x5A2205), symbol: "cup.and.saucer", episodes: [], episodeCount: 152, followed: false),
            SampleShow(id: "bedtime-stories", title: "Bedtime Stories for Grown-ups", author: "Milo Archer", summary: "", category: "Fiction", colors: (0x4263EB, 0x101A4D), symbol: "moon.zzz", episodes: [], episodeCount: 300, followed: false),
        ],
        featuredChapters: ["Welcome back", "What a feed really is", "Who owns the subscribe button", "Listener mail", "Chapters, transcripts and other gifts", "Paying the people you listen to", "Moving your shows in one file", "Next time"],
        transcript: [
            ("Ama", "So here's the thing I keep coming back to."),
            ("Ama", "A podcast is just a file on the web, and a list that points to it."),
            ("Theo", "Which is why anyone can make one, and anyone can listen."),
            ("Theo", "No account, no app store for shows, no permission."),
            ("Ama", "And the list itself, the feed, belongs to whoever publishes it."),
            ("Theo", "Right. If you move to a different host, you take your listeners with you."),
            ("Ama", "That still surprises people."),
            ("Theo", "It surprised me. I thought the app owned the show."),
            ("Ama", "The app is just the player. Like a radio."),
            ("Theo", "A radio that remembers where you stopped."),
            ("Ama", "And now it can show chapters, and a transcript like this one."),
            ("Theo", "Hello, everyone reading along."),
            ("Ama", "Transcripts matter more than people think."),
            ("Ama", "For anyone who can't hear well, for searching, for quoting us correctly."),
            ("Theo", "For quoting us correctly, mostly."),
            ("Ama", "We had a lovely letter about that from a listener in Lisbon."),
            ("Theo", "She teaches English and uses our episodes in class."),
            ("Ama", "With the transcript on the board."),
            ("Theo", "That's the best use of this show I've heard of."),
            ("Ama", "Then there's the subscribe button."),
            ("Theo", "Who owns it, you mean."),
            ("Ama", "When a big platform decides what you see first, that's a kind of ownership."),
            ("Theo", "An open feed doesn't have a front page. You choose."),
            ("Ama", "And you can take your whole list to another app in one file."),
            ("Theo", "OPML. The least exciting name for a very good idea."),
            ("Ama", "Let's talk about paying creators directly."),
            ("Theo", "Value for value. You listen, and if it was worth something, you send something back."),
            ("Ama", "From your own wallet, straight to the people who made it."),
            ("Theo", "No middleman taking a cut, no paywall."),
            ("Ama", "And no obligation. Most people won't, and that's fine."),
        ],
        hosts: ["Theo Lindqvist", "Ama Boateng"],
        recipients: [("Theo Lindqvist", 45), ("Ama Boateng", 45), ("Juno Park (editing)", 7), ("Sound design", 3)],
        support: "Support the show"
    )

    static let greek = SampleCatalogue(
        followed: [
            SampleShow(id: "signal-garden", title: "Ψηφιακός κήπος", author: "Νίκος Καλλέργης και Δανάη Σταύρου",
                       summary: "Δύο φίλοι μιλούν για τον ανοιχτό ιστό, την ιδιωτικότητα και τα εργαλεία που επιλέγουμε.", category: "Technology",
                       colors: (0x0B7285, 0x0B2A3C), symbol: "antenna.radiowaves.left.and.right",
                       episodes: ["Η ροή σας, δική σας", "Γιατί το κινητό μιλάει τόσο πολύ", "Ένας μικρός ιστός για μικρές παρέες", "Οι κωδικοί, επιτέλους απλά", "Το ήσυχο διαδίκτυο"], episodeCount: 148),
            SampleShow(id: "open-source-hour", title: "Ώρα ανοιχτού κώδικα", author: "Γιώργος Ζαφειρίου",
                       summary: "Συζητήσεις με όσους κρατούν ζωντανό το ελεύθερο λογισμικό.", category: "Technology",
                       colors: (0x364FC7, 0x1B1F4B), symbol: "chevron.left.forwardslash.chevron.right",
                       episodes: ["Συντηρητές σε διακοπές", "Η πρώτη συνεισφορά", "Άδειες χωρίς δικηγόρους", "Ποιος πληρώνει τα κοινά"], episodeCount: 87),
            SampleShow(id: "island-stories", title: "Ιστορίες του νησιού", author: "Ελένη Μαυρίδου",
                       summary: "Ιστορίες για νησιά, λιμάνια και ανθρώπους που έζησαν με τη θάλασσα.", category: "History",
                       colors: (0xE8A15A, 0x8A3B12), symbol: "building.columns",
                       episodes: ["Το τετράδιο του φαροφύλακα", "Οι σφουγγαράδες του νότου", "Όταν σταμάτησε το πλοίο", "Ένα λιμάνι τον χειμώνα"], episodeCount: 63),
            SampleShow(id: "old-maps", title: "Παλιοί χάρτες", author: "Κατερίνα Δούκα",
                       summary: "Κάθε χάρτης λέει μια ιστορία. Τους διαβάζουμε έναν έναν.", category: "History",
                       colors: (0xB08968, 0x4A3221), symbol: "map",
                       episodes: ["Ακτές σχεδιασμένες από μνήμης", "Το νησί που δεν υπήρξε", "Χάρτες για ναυτικούς", "Δρόμοι που μετακόμισαν"], episodeCount: 41),
            SampleShow(id: "quiet-orbit", title: "Ήσυχη τροχιά", author: "Δρ Άρης Λεβέντης",
                       summary: "Επιστήμη του διαστήματος, αργά και καθαρά.", category: "Science",
                       colors: (0x5F3DC4, 0x150B33), symbol: "moon.stars",
                       episodes: ["Γιατί απομακρύνεται η Σελήνη", "Ακούγοντας τους κομήτες", "Ένας χρόνος στον Άρη", "Το χρώμα του αστρικού φωτός"], episodeCount: 112),
            SampleShow(id: "salt-and-thyme", title: "Αλάτι και θυμάρι", author: "Μαρίνα Αλεξίου",
                       summary: "Σπιτική μαγειρική από μικρές κουζίνες της Μεσογείου.", category: "Arts",
                       colors: (0x82A33D, 0x2F4A12), symbol: "fork.knife",
                       episodes: ["Ψωμί χωρίς συνταγή", "Δέκα ιδέες με λεμόνια", "Φασόλια σε χαμηλή φωτιά", "Κολατσιό για το πλοίο"], episodeCount: 76),
            SampleShow(id: "morning-dispatch", title: "Πρωινή ανταπόκριση", author: "Η σύνταξη της Ανταπόκρισης",
                       summary: "Οι ειδήσεις της ημέρας σε είκοσι λεπτά, κάθε καθημερινή.", category: "News",
                       colors: (0xE03131, 0x5C0B0B), symbol: "newspaper",
                       episodes: ["Δευτέρα: τι έρχεται αυτή την εβδομάδα", "Παρασκευή: η εβδομάδα που πέρασε", "Πέμπτη: ενέργεια και τιμές", "Τετάρτη: εκλογές στο εξωτερικό"], episodeCount: 530),
            SampleShow(id: "night-ferry", title: "Το νυχτερινό πλοίο", author: "Στέλιος Ραφτόπουλος",
                       summary: "Μικρές ιστορίες για το μεγάλο ταξίδι.", category: "Fiction",
                       colors: (0x1C3D6E, 0x070F1F), symbol: "ferry",
                       episodes: ["Ο επιβάτης της καμπίνας εννέα", "Ομίχλη στο στενό", "Το τραγούδι του λαθρεπιβάτη", "Το τελευταίο πλοίο"], episodeCount: 34),
            SampleShow(id: "small-steps", title: "Μικρά βήματα", author: "Ιωάννα Πετρίδου",
                       summary: "Ήπιες συνήθειες για μια πιο υγιή εβδομάδα.", category: "Health & Fitness",
                       colors: (0x20C997, 0x0B4A3A), symbol: "figure.walk",
                       episodes: ["Συναντήσεις με περπάτημα", "Ο ύπνος, με ειλικρίνεια", "Διατάσεις στο γραφείο", "Μαγειρική για έναν"], episodeCount: 58),
            SampleShow(id: "touchline", title: "Στην κερκίδα", author: "Μάνος Κυριακίδης",
                       summary: "Ερασιτεχνικό ποδόσφαιρο, από όσους στέκονται στο πλάι.", category: "Sports",
                       colors: (0x2B8A3E, 0x0B2E14), symbol: "sportscourt",
                       episodes: ["Ο εθελοντής διαιτητής", "Η εποχή της λάσπης", "Όνειρα κυπέλλου", "Προπόνηση στο σκοτάδι"], episodeCount: 95),
        ],
        directoryOnly: [
            SampleShow(id: "harbour-stories", title: "Ιστορίες του λιμανιού", author: "Θοδωρής Βλάχος", summary: "", category: "History", colors: (0x1098AD, 0x0B3A44), symbol: "sailboat", episodes: [], episodeCount: 120, followed: false),
            SampleShow(id: "stories-from-the-stacks", title: "Ιστορίες από τη βιβλιοθήκη", author: "Δημοτική Βιβλιοθήκη Λύχνος", summary: "", category: "Books", colors: (0xC2255C, 0x4A0B22), symbol: "books.vertical", episodes: [], episodeCount: 210, followed: false),
            SampleShow(id: "small-town-stories", title: "Ιστορίες της γειτονιάς", author: "Άννα Φραγκιαδάκη", summary: "", category: "Society & Culture", colors: (0xF08C00, 0x5C3600), symbol: "house", episodes: [], episodeCount: 64, followed: false),
            SampleShow(id: "stories-at-sea", title: "Ιστορίες της θάλασσας", author: "Καπετάν Λευτέρης", summary: "", category: "History", colors: (0x1971C2, 0x0B2647), symbol: "water.waves", episodes: [], episodeCount: 39, followed: false),
            SampleShow(id: "kitchen-table-stories", title: "Ιστορίες της κουζίνας", author: "Νεφέλη και Ρένα", summary: "", category: "Arts", colors: (0xE8590C, 0x5A2205), symbol: "cup.and.saucer", episodes: [], episodeCount: 152, followed: false),
            SampleShow(id: "bedtime-stories", title: "Ιστορίες για μεγάλους πριν τον ύπνο", author: "Μίλτος Αρχοντής", summary: "", category: "Fiction", colors: (0x4263EB, 0x101A4D), symbol: "moon.zzz", episodes: [], episodeCount: 300, followed: false),
        ],
        featuredChapters: ["Καλώς ήρθατε", "Τι είναι στ' αλήθεια μια ροή", "Ποιος ελέγχει το κουμπί της συνδρομής", "Τα γράμματά σας", "Κεφάλαια, απομαγνητοφωνήσεις και άλλα δώρα", "Πληρώνοντας όσους ακούτε", "Όλα σας τα podcast σε ένα αρχείο", "Την επόμενη φορά"],
        transcript: [
            ("Δανάη", "Λοιπόν, υπάρχει κάτι που μου έρχεται συνέχεια στο μυαλό."),
            ("Δανάη", "Ένα podcast είναι απλώς ένα αρχείο στον ιστό και μια λίστα που δείχνει σε αυτό."),
            ("Νίκος", "Γι' αυτό μπορεί ο καθένας να φτιάξει ένα, και ο καθένας να το ακούσει."),
            ("Νίκος", "Χωρίς λογαριασμό, χωρίς άδεια από κανέναν."),
            ("Δανάη", "Και η λίστα, η ροή, ανήκει σε όποιον τη δημοσιεύει."),
            ("Νίκος", "Ακριβώς. Αν αλλάξεις πάροχο, παίρνεις μαζί και τους ακροατές σου."),
            ("Δανάη", "Αυτό ακόμα εκπλήσσει τον κόσμο."),
            ("Νίκος", "Εμένα με εξέπληξε. Νόμιζα ότι η εφαρμογή είχε την εκπομπή."),
            ("Δανάη", "Η εφαρμογή είναι μόνο η συσκευή αναπαραγωγής. Σαν ένα ραδιόφωνο."),
            ("Νίκος", "Ένα ραδιόφωνο που θυμάται πού σταμάτησες."),
            ("Δανάη", "Και τώρα δείχνει κεφάλαια, και κείμενο σαν αυτό εδώ."),
            ("Νίκος", "Γεια σε όσους διαβάζουν μαζί μας."),
            ("Δανάη", "Οι απομαγνητοφωνήσεις έχουν μεγαλύτερη σημασία απ' όσο νομίζουμε."),
            ("Δανάη", "Για όσους δεν ακούν καλά, για την αναζήτηση, για να μας παραθέτουν σωστά."),
            ("Νίκος", "Κυρίως για να μας παραθέτουν σωστά."),
            ("Δανάη", "Πήραμε ένα όμορφο γράμμα γι' αυτό από μια ακροάτρια στη Θεσσαλονίκη."),
            ("Νίκος", "Διδάσκει αγγλικά και χρησιμοποιεί τα επεισόδιά μας στην τάξη."),
            ("Δανάη", "Με το κείμενο στον πίνακα."),
            ("Νίκος", "Καλύτερη χρήση της εκπομπής μας δεν έχω ακούσει."),
            ("Δανάη", "Μετά είναι το κουμπί της συνδρομής."),
            ("Νίκος", "Ποιος το ελέγχει, εννοείς."),
            ("Δανάη", "Όταν μια μεγάλη πλατφόρμα αποφασίζει τι βλέπεις πρώτο, αυτό είναι ένα είδος ιδιοκτησίας."),
            ("Νίκος", "Μια ανοιχτή ροή δεν έχει πρωτοσέλιδο. Διαλέγεις εσύ."),
            ("Δανάη", "Και μπορείς να πάρεις όλη τη λίστα σου σε άλλη εφαρμογή, με ένα αρχείο."),
            ("Νίκος", "OPML. Το πιο βαρετό όνομα για μια πολύ καλή ιδέα."),
            ("Δανάη", "Ας μιλήσουμε για την απευθείας στήριξη των δημιουργών."),
            ("Νίκος", "Value for value. Ακούς, και αν άξιζε κάτι, στέλνεις κάτι πίσω."),
            ("Δανάη", "Από το δικό σου πορτοφόλι, κατευθείαν σε όσους το έφτιαξαν."),
            ("Νίκος", "Χωρίς μεσάζοντα που κρατά ποσοστό, χωρίς συνδρομή."),
            ("Δανάη", "Και χωρίς καμία υποχρέωση. Οι περισσότεροι δεν θα στείλουν, και είναι εντάξει."),
        ],
        hosts: ["Νίκος Καλλέργης", "Δανάη Σταύρου"],
        recipients: [("Νίκος Καλλέργης", 45), ("Δανάη Σταύρου", 45), ("Ηλέκτρα Νικολάου (μοντάζ)", 7), ("Ηχητικός σχεδιασμός", 3)],
        support: "Στηρίξτε την εκπομπή"
    )
}

// MARK: - Documents

enum SampleDocuments {
    static func esc(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    static func rfc822(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "GMT")
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        return f.string(from: d)
    }

    static func hms(_ s: Double) -> String {
        let t = Int(s)
        return String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60)
    }

    static func feed(_ show: SampleShow) -> String {
        let c = SampleCatalogue.current
        let base = "https://\(SampleLibrary.host)"
        let featured = show.id == "signal-garden"
        let now = Date()
        var channelExtras = ""
        if featured {
            let people = c.hosts.map { "<podcast:person role=\"host\">\(esc($0))</podcast:person>" }.joined(separator: "\n")
            let recipients = c.recipients.enumerated().map { i, r in
                // A made-up 33-byte node key that looks like one (deterministic, so screenshots repeat).
                var x = UInt64(0x9E3779B97F4A7C15) &* UInt64(i + 1)
                let address = "03" + (0..<32).map { _ in x = x &* 6364136223846793005 &+ 1442695040888963407; return String(format: "%02x", UInt8(truncatingIfNeeded: x >> 33)) }.joined()
                return "<podcast:valueRecipient name=\"\(esc(r.0))\" type=\"node\" address=\"\(address)\" split=\"\(r.1)\"/>"
            }.joined(separator: "\n")
            channelExtras = """
            \(people)
            <podcast:funding url="\(base)/support/\(show.id)">\(esc(c.support))</podcast:funding>
            <podcast:value type="lightning" method="keysend" suggested="0.00000005000">
            \(recipients)
            </podcast:value>
            """
        }
        // Shows are released on different days, so Listen Now mixes them.
        let stagger = Double(show.id.unicodeScalars.reduce(0) { $0 + Int($1.value) } % 5) * 3600 * 9
        let items = show.episodes.enumerated().map { n, title -> String in
            let date = now.addingTimeInterval(-(Double(n) * 7 * 86400 + 86400 * 0.6 + stagger))
            let duration = featured && n == 0 ? SampleCatalogue.featuredDuration : Double(28 + (n * 13 + show.title.count) % 40) * 60
            var extras = ""
            if featured && n == 0 {
                extras = """
                <podcast:chapters url="\(base)/chapters/\(show.id)-0.json" type="application/json+chapters"/>
                <podcast:transcript url="\(base)/transcripts/\(show.id)-0.json" type="application/json" language="\(SampleLibrary.greek ? "el" : "en")"/>
                """
            } else if n < 2 {
                extras = "<podcast:chapters url=\"\(base)/chapters/\(show.id)-\(n).json\" type=\"application/json+chapters\"/>"
            }
            return """
            <item>
              <title>\(esc(title))</title>
              <guid isPermaLink="false">\(show.id)-\(n)</guid>
              <pubDate>\(rfc822(date))</pubDate>
              <description>\(esc(show.summary))</description>
              <enclosure url="\(base)/audio/\(show.id)-\(n).m4a" length="\(Int(duration) * 8000)" type="audio/mp4"/>
              <itunes:duration>\(hms(duration))</itunes:duration>
              <itunes:episode>\(show.episodeCount - n)</itunes:episode>
              \(extras)
            </item>
            """
        }.joined(separator: "\n")
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd" xmlns:podcast="https://podcastindex.org/namespace/1.0">
        <channel>
        <title>\(esc(show.title))</title>
        <link>\(base)/shows/\(show.id)</link>
        <description>\(esc(show.summary))</description>
        <language>\(SampleLibrary.greek ? "el" : "en-gb")</language>
        <itunes:author>\(esc(show.author))</itunes:author>
        <itunes:image href="\(base)/art/\(SampleLibrary.greek ? "el" : "en")/\(show.id).png"/>
        <itunes:category text="\(esc(show.category))"/>
        <itunes:explicit>false</itunes:explicit>
        <podcast:locked>yes</podcast:locked>
        \(channelExtras)
        \(items)
        </channel>
        </rss>
        """
    }

    static func chapters(_ name: String) -> Data {
        let c = SampleCatalogue.current
        let titles: [String]
        let total: Double
        if name == "signal-garden-0" {
            titles = c.featuredChapters
            total = SampleCatalogue.featuredDuration
        } else {
            titles = Array(c.featuredChapters.prefix(5))
            total = 30 * 60
        }
        let starts = [0.0, 0.07, 0.19, 0.31, 0.46, 0.62, 0.78, 0.93]
        let chapters = titles.enumerated().map { i, t in ["startTime": (starts[i] * total).rounded(), "title": t] as [String: Any] }
        return (try? JSONSerialization.data(withJSONObject: ["version": "1.2.0", "chapters": chapters])) ?? Data()
    }

    /// Lines every 7 seconds across the whole episode, so the highlighted line is always in view.
    static func transcript() -> Data {
        let lines = SampleCatalogue.current.transcript
        var segments: [[String: Any]] = []
        var t = 0.0
        var i = 0
        while t < SampleCatalogue.featuredDuration {
            let (speaker, body) = lines[i % lines.count]
            let length = 3.0 + Double(body.count) / 18
            segments.append(["speaker": speaker, "startTime": t, "endTime": t + length, "body": body])
            t += length + 0.6
            i += 1
        }
        return (try? JSONSerialization.data(withJSONObject: ["version": "1.0.0", "segments": segments])) ?? Data()
    }

    static func directory(matching term: String?) -> Data {
        let all = SampleCatalogue.current.all
        var picked = all
        if let term, !term.isEmpty {
            let fold = { (s: String) in s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
            let matches = all.filter { fold($0.title + " " + $0.author).contains(fold(term)) }
            if matches.count >= 3 { picked = matches }
        }
        let results = picked.enumerated().map { i, s -> [String: Any] in
            ["collectionId": 9_000_000 + i, "collectionName": s.title, "artistName": s.author,
             "feedUrl": "https://\(SampleLibrary.host)/feeds/\(s.id).xml",
             "artworkUrl600": "https://\(SampleLibrary.host)/art/\(SampleLibrary.greek ? "el" : "en")/\(s.id).png",
             "primaryGenreName": s.category, "trackCount": s.episodeCount]
        }
        return (try? JSONSerialization.data(withJSONObject: ["resultCount": results.count, "results": results])) ?? Data()
    }

    /// Podcast Index answers: only the Lightning value search returns shows (those in `valueShows` that match),
    /// with the same Apple IDs as `directory`, so the merged results carry the Value badge.
    static let valueShows: Set<String> = ["signal-garden", "harbour-stories", "stories-at-sea"]

    static func podcastIndex(matching term: String?, valueOnly: Bool) -> Data {
        guard valueOnly else { return Data(#"{"feeds":[]}"#.utf8) }
        let all = SampleCatalogue.current.all
        let fold = { (s: String) in s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        let feeds = all.enumerated().filter { _, s in
            valueShows.contains(s.id) && (term.map { fold(s.title + " " + s.author).contains(fold($0)) } ?? true)
        }.map { i, s -> [String: Any] in
            ["id": 7_000_000 + i, "title": s.title, "author": s.author, "itunesId": 9_000_000 + i,
             "url": "https://\(SampleLibrary.host)/feeds/\(s.id).xml",
             "artwork": "https://\(SampleLibrary.host)/art/\(SampleLibrary.greek ? "el" : "en")/\(s.id).png",
             "episodeCount": s.episodeCount, "categories": ["1": s.category]]
        }
        return (try? JSONSerialization.data(withJSONObject: ["feeds": feeds])) ?? Data()
    }

    static func chart() -> Data {
        let ids = SampleCatalogue.current.all.enumerated().map { i, _ in ["id": String(9_000_000 + i)] }
        return (try? JSONSerialization.data(withJSONObject: ["feed": ["results": ids]])) ?? Data()
    }
}

// MARK: - Local server

final class SampleServer: URLProtocol {
    static let hosts: Set<String> = [SampleLibrary.host, "itunes.apple.com", "rss.marketingtools.apple.com", "api.podcastindex.org"]

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host.map { hosts.contains($0) } ?? false
    }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        let path = url.path
        let name = url.deletingPathExtension().lastPathComponent
        var body: Data?
        var type = "application/json"
        switch url.host {
        case "itunes.apple.com":
            let term = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "term" }?.value
            body = SampleDocuments.directory(matching: path.hasSuffix("lookup") ? nil : term)
        case "rss.marketingtools.apple.com":
            body = SampleDocuments.chart()
        case "api.podcastindex.org":
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            if path.hasSuffix("byperson") { body = Data(#"{"items":[]}"#.utf8) }
            else { body = SampleDocuments.podcastIndex(matching: items.first { $0.name == "q" }?.value,
                                                       valueOnly: items.contains { $0.name == "val" }) }
        default:
            if path.hasPrefix("/feeds/"), let show = SampleCatalogue.show(name) {
                body = Data(SampleDocuments.feed(show).utf8); type = "application/rss+xml"
            } else if path.hasPrefix("/art/") {
                body = SampleArt.png(name); type = "image/png"
            } else if path.hasPrefix("/chapters/") {
                body = SampleDocuments.chapters(name)
            } else if path.hasPrefix("/transcripts/") {
                body = SampleDocuments.transcript()
            }
        }
        let status = body == nil ? 404 : 200
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": type])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body ?? Data())
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

// MARK: - Artwork

enum SampleArt {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [String: Data] = [:]

    static func png(_ id: String) -> Data? {
        lock.lock(); defer { lock.unlock() }
        return cache[id]
    }

    @MainActor
    static func renderAll() {
        for show in SampleCatalogue.current.all {
            let renderer = ImageRenderer(content: Cover(show: show))
            renderer.scale = 1
            guard let cg = renderer.cgImage else { continue }
            let data = NSMutableData()
            guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { continue }
            CGImageDestinationAddImage(dest, cg, nil)
            CGImageDestinationFinalize(dest)
            lock.lock(); cache[show.id] = data as Data; lock.unlock()
        }
    }

    struct Cover: View {
        let show: SampleShow
        var body: some View {
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: [Color(hex: show.colors.0), Color(hex: show.colors.1)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: show.symbol)
                    .font(.system(size: 210, weight: .light))
                    .foregroundStyle(.white.opacity(0.92))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .offset(y: 60)
                Text(show.title)
                    .font(.system(size: 62, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.5)
                    .padding(40)
            }
            .frame(width: 600, height: 600)
            .environment(\.colorScheme, .dark)
        }
    }
}

// MARK: - Audio

enum SampleAudio {
    /// A silent AAC file as long as the featured episode, stored where downloads live.
    static func silenceFileName() async -> String? {
        let name = "akroasi-sample-silence.m4a"
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Downloads", isDirectory: true)
        let url = dir.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: url.path) { return name }
        return await Task.detached(priority: .userInitiated) { () -> String? in
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let rate = 16_000.0
            guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1) else { return nil }
            let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 24_000]
            guard let file = try? AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false),
                  let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(rate * 10)) else { return nil }
            buffer.frameLength = buffer.frameCapacity
            if let samples = buffer.floatChannelData?[0] { samples.update(repeating: 0, count: Int(buffer.frameLength)) } // silence
            var written = 0.0
            while written < SampleCatalogue.featuredDuration {
                do { try file.write(from: buffer) } catch { return nil }
                written += 10
            }
            return name
        }.value
    }
}
#endif
