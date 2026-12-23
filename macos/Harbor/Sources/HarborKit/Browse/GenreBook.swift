// The people and subjects a genre's page shows beside its rows (feed/genre-spotlights.ts,
// genre-topics.ts), and Wikidata's names of the countries (country-qid.ts).

enum GenreBook {
    /// Name | what of theirs | their craft (Acting, Directing, Writing) | "p" for a presenter | other genres that count | the name to look up
    static let people: [String: [String]] = [
        "Western": [
            "Clint Eastwood|Westerns|a",
            "John Wayne|His Best|a",
            "Sergio Leone|Spaghetti Westerns|d",
            "John Ford|Frontier Classics|d",
            "Kurt Russell|Modern Saddles|a",
            "Kevin Costner|Open Range|a",
            "Sam Peckinpah|Wild Bunch Era|d",
            "Tommy Lee Jones|Lone Stars|a",
        ],
        "Action": [
            "Arnold Schwarzenegger|Pure Action|a",
            "Keanu Reeves|Modern Classics|a",
            "Tom Cruise|Stunts & Spies|a",
            "Sylvester Stallone|Old-school Heat|a",
            "Jackie Chan|Kung Fu & Chaos|a",
            "Charlize Theron|Action Heroine|a",
            "Jason Statham|Fast Hands|a",
            "Bruce Willis|Hard Boiled|a",
            "Michelle Yeoh|Martial Grace|a",
            "James Cameron|Blockbuster Maker|d",
            "John Woo|Bullet Ballet|d",
            "Chad Stahelski|Gun-Fu|d",
        ],
        "Drama": [
            "Martin Scorsese|Director's Cut|d",
            "Daniel Day-Lewis|Three-Time Oscar|a",
            "Meryl Streep|Career Drama|a",
            "Robert De Niro|Heavy Hitters|a",
            "Denzel Washington|Towering Roles|a",
            "Joaquin Phoenix|Raw Nerve|a",
            "Cate Blanchett|Commanding Range|a",
            "Al Pacino|Big Swings|a",
            "Philip Seymour Hoffman|Quiet Force|a",
            "Paul Thomas Anderson|American Epics|d",
            "Anthony Hopkins|Master Class|a",
            "Frances McDormand|No Frills|a",
        ],
        "Crime": [
            "Martin Scorsese|Crime Films|d",
            "Quentin Tarantino|Tarantino Picks|d",
            "Al Pacino|Mob & Cops|a",
            "Robert De Niro|Made Men|a",
            "Joe Pesci|Mob Cinema|a",
            "Michael Mann|Cool Heists|d",
            "James Gandolfini|The Boss|a",
            "Brian De Palma|Gangster Opera|d",
            "Ray Liotta|Wiseguys|a",
            "Denzel Washington|Both Sides of the Law|a",
        ],
        "Sci-Fi": [
            "Denis Villeneuve|Modern Sci-Fi|d",
            "Christopher Nolan|Mind-benders|d",
            "Ridley Scott|Worlds Apart|d",
            "James Cameron|Future Worlds|d",
            "Steven Spielberg|Wonder & Dread|d",
            "Sigourney Weaver|Genre Icon|a",
            "Harrison Ford|Spacefarer|a",
            "Jeff Goldblum|Chaos Theory|a",
        ],
        "Horror": [
            "John Carpenter|Genre Master|d",
            "Jordan Peele|Modern Horror|d",
            "Stephen King|King Adaptations|w",
            "Mike Flanagan|Slow Burns|d",
            "Wes Craven|Nightmare Maker|d",
            "James Wan|Modern Frights|d",
            "Ari Aster|Dread Incarnate|d",
            "Guillermo del Toro|Beautiful Monsters|d",
            "Jamie Lee Curtis|Scream Queen|a",
            "Toni Collette|Unraveling|a",
            "Robert Englund|The Boogeyman|a",
        ],
        "Comedy": [
            "Jim Carrey|Rubber-Faced Genius|a",
            "Adam Sandler|Sandman Picks|a",
            "Will Ferrell|Lead Roles|a",
            "Steve Carell|His Comedy|a",
            "Eddie Murphy|Live Wire|a",
            "Seth Rogen|Stoner Auteur|a",
            "Jonah Hill|Fast Mouth|a",
            "Dave Chappelle|Sketch & Screen|a",
            "Bill Murray|Deadpan King|a",
            "Ben Stiller|Awkward Hero|a",
            "Melissa McCarthy|Force of Nature|a",
            "Kristen Wiig|Sketch Royalty|a",
            "Mike Myers|Character Work|a",
            "Tina Fey|Sharp Wit|a",
            "Robin Williams|Manic Heart|a",
            "Edgar Wright|Brit Comedy|d",
            "Judd Apatow|Hangout Comedy|d",
            "Mel Brooks|Parody Master|d",
        ],
        "Thriller": [
            "Alfred Hitchcock|The Master|d",
            "David Fincher|Dark Thrillers|d",
            "Denzel Washington|Tense Performances|a",
            "Christopher Nolan|Ticking Clocks|d",
            "Brian De Palma|Paranoia|d",
            "Jake Gyllenhaal|On Edge|a",
            "Jodie Foster|Nerve|a",
            "Anthony Hopkins|Quiet Menace|a",
        ],
        "Animation": [
            "Hayao Miyazaki|Ghibli Magic|d",
            "Brad Bird|Pixar Greats|d",
            "Pete Docter|Heartstrings|d",
            "Henry Selick|Stop-Motion|d",
            "Makoto Shinkai|Painted Skies|d",
            "Andrew Stanton|Worlds of Wonder|d",
            "Genndy Tartakovsky|Kinetic Style|d",
            "Tim Burton|Gothic Whimsy|d",
        ],
        "Mystery": [
            "David Fincher|Whodunits|d",
            "Rian Johnson|Modern Mysteries|d",
            "Alfred Hitchcock|Classic Mystery|d",
            "David Lynch|Dreamlogic|d",
            "Bong Joon-ho|Twist Endings|d",
            "Denis Villeneuve|Slow Reveal|d",
        ],
        "Romance": [
            "Ryan Gosling|Heartbreak Chronicles|a",
            "Julia Roberts|Leading Lady|a",
            "Hugh Grant|Romcom Royalty|a",
            "Nora Ephron|Ephron Romcoms|d",
            "Meg Ryan|Romcom Sweetheart|a",
            "Rachel McAdams|Modern Romance|a",
            "Richard Linklater|Before Trilogy|d",
            "Audrey Hepburn|Timeless|a",
        ],
        "Adventure": [
            "Steven Spielberg|Adventure Master|d",
            "Harrison Ford|Indy & Beyond|a",
            "Peter Jackson|Epic Quests|d",
            "Chris Pratt|Modern Explorer|a",
            "James Cameron|Uncharted Worlds|d",
            "Ron Howard|Grand Journeys|d",
            "Sam Neill|Into the Wild|a",
        ],
        "Documentary": [
            "Werner Herzog|Werner's World|d",
            "Errol Morris|Investigative Docs|d",
            "David Attenborough|Nature Films|a|p",
            "Louis Theroux|Field Reports|a|p",
            "Michael Moore|Provocations|d",
            "Ken Burns|American History|d",
            "Asif Kapadia|Archive Portraits|d",
        ],
        "Fantasy": [
            "Peter Jackson|Middle-earth Maker|d",
            "Guillermo del Toro|Dark Fantasy|d",
            "Hayao Miyazaki|Animated Worlds|d",
            "Tim Burton|Gothic Tales|d",
            "Terry Gilliam|Mad Visions|d",
            "Ian McKellen|Wizards & Kings|a",
        ],
        "War": [
            "Steven Spielberg|War Films|d||18,36",
            "Stanley Kubrick|Anti-War|d||18,35",
            "Kathryn Bigelow|Modern Warfare|d||18,53,36",
            "Oliver Stone|Vietnam & After|d||18,36",
            "Christopher Nolan|The Home Front|d||18,36,28",
            "Clint Eastwood|Both Flags|d||18,36",
            "Sam Mendes|The Trenches|d||18,36",
            "Mel Gibson|Frontline Valor|d||18,36",
        ],
        "Family": [
            "Steven Spielberg|For Everyone|d",
            "Robin Williams|Family Heart|a",
            "Tom Hanks|Family Favorites|a",
            "Chris Columbus|Holiday Classics|d",
            "Brad Bird|All Ages|d",
            "Robert Zemeckis|Movie Magic|d",
        ],
        "History": [
            "Steven Spielberg|True Stories|d",
            "Ridley Scott|Epics & Empires|d",
            "Daniel Day-Lewis|Period Greats|a",
            "Stanley Kubrick|Grand Canvases|d",
            "Sam Mendes|Historical Drama|d",
            "Anthony Hopkins|Men of History|a",
            "Cate Blanchett|Queens & Icons|a",
        ],
        "Music": [
            "Damien Chazelle|Jazz & Showbiz|d",
            "Cameron Crowe|Music Films|d",
            "Bradley Cooper|Music Roles|a",
            "Baz Luhrmann|Maximalist Musicals|d",
            "Austin Butler|The King|a",
        ],
    ]

    struct Topic: Sendable { let id: String, title: String, kicker: String, keywords: [String], genres: String?, votes: Int }

    static let topics: [String: [Topic]] = [
        "Western": [
            Topic(id: "spaghetti-westerns", title: "Spaghetti Westerns", kicker: "Leone, Corbucci, dust and dynamite", keywords: ["spaghetti western", "italian western"], genres: nil, votes: 5),
            Topic(id: "revisionist-westerns", title: "Revisionist Westerns", kicker: "The myth, reconsidered", keywords: ["revisionist western", "anti-western", "neo-western"], genres: nil, votes: 5),
            Topic(id: "outlaw-westerns", title: "Outlaws & Bounty Hunters", kicker: "Wanted dead or alive", keywords: ["outlaw", "bounty hunter", "gunslinger", "wild west"], genres: nil, votes: 10),
        ],
        "Sci-Fi": [
            Topic(id: "ufo-disclosure", title: "UFOs & Disclosure", kicker: "Sightings, contact, the unknown", keywords: ["ufo", "alien encounter", "extraterrestrial", "alien abduction"], genres: "99", votes: 3),
            Topic(id: "space-exploration", title: "Space Exploration", kicker: "Real journeys beyond Earth", keywords: ["space program", "nasa", "astronaut", "moon landing", "mars"], genres: "99", votes: 5),
            Topic(id: "ai-future", title: "AI & The Future", kicker: "Where machines are taking us", keywords: ["artificial intelligence", "robot", "cybernetic", "future"], genres: "99", votes: 5),
        ],
        "Horror": [
            Topic(id: "true-paranormal", title: "Paranormal Cases", kicker: "Reportedly real", keywords: ["haunted house", "paranormal", "supernatural", "exorcism"], genres: "99", votes: 3),
        ],
        "Crime": [
            Topic(id: "true-crime", title: "True Crime", kicker: "Real cases, real consequences", keywords: ["true crime", "serial killer", "investigation", "murder"], genres: "99", votes: 10),
        ],
        "Music": [
            Topic(id: "concert-films", title: "Concert Films", kicker: "Front row seat", keywords: ["concert", "live performance", "music tour"], genres: nil, votes: 10),
            Topic(id: "music-docs", title: "Music Documentaries", kicker: "Behind the sound", keywords: ["musician", "band", "music industry"], genres: "99", votes: 8),
        ],
        "War": [
            Topic(id: "wwii-docs", title: "WWII on Film", kicker: "The real footage", keywords: ["world war ii", "nazi", "holocaust"], genres: "99", votes: 8),
            Topic(id: "modern-war-docs", title: "Modern Warfare", kicker: "Wars of our time", keywords: ["iraq war", "afghanistan war", "vietnam war"], genres: "99", votes: 8),
        ],
        "History": [
            Topic(id: "ancient-civ", title: "Ancient Civilizations", kicker: "Lost worlds rediscovered", keywords: ["ancient rome", "ancient egypt", "ancient greece", "archaeology"], genres: "99", votes: 5),
        ],
    ]

    /// "ADQ228": two letters, then Wikidata's name.
    static let countries: [String: String] = Dictionary(uniqueKeysWithValues: """
        ACQ31890709 ADQ228 AEQ878 AFQ889 AGQ781 AIQ25228 ALQ222 AMQ399 ANQ25227 AOQ916 AQQ51 ARQ414 ASQ16641 ATQ40 AUQ408 AWQ21203
        AXQ5689 AZQ227 BAQ225 BBQ244 BDQ902 BEQ31 BFQ965 BGQ219 BHQ398 BIQ967 BJQ962 BLQ25362 BMQ23635 BNQ921 BOQ750 BQQ27561
        BRQ155 BSQ778 BTQ917 BVQ23408 BWQ963 BYQ184 BZQ242 CAQ16 CCQ36004 CDQ974 CFQ929 CGQ971 CHQ39 CIQ1008 CKQ26988 CLQ298
        CMQ1009 CNQ148 COQ739 CPQ161258 CQQ3405693 CRQ800 CSQ37024 CUQ241 CVQ1011 CWQ25279 CXQ31063 CYQ229 CZQ213 DDQ16957 DEQ183 DGQ184851
        DJQ977 DKQ35 DMQ784 DOQ786 DZQ262 ECQ736 EEQ191 EGQ79 EHQ6250 ERQ986 ESQ29 ETQ115 FIQ33 FJQ712 FKQ9648 FMQ702
        FOQ4628 FRQ142 GAQ1000 GBQ145 GDQ769 GEQ230 GFQ3769 GGQ25230 GHQ117 GIQ1410 GLQ223 GMQ1005 GNQ1006 GPQ17012 GQQ983 GRQ41
        GSQ35086 GTQ774 GUQ16635 GWQ1007 GYQ734 HKQ8646 HMQ131198 HNQ783 HRQ224 HTQ790 HUQ28 IDQ252 IEQ27 ILQ801 IMQ9676 INQ668
        IOQ43448 IQQ796 IRQ794 ISQ189 ITQ38 JEQ785 JMQ766 JOQ810 JPQ17 KEQ114 KGQ813 KHQ424 KIQ710 KMQ970 KNQ763 KPQ423
        KRQ884 KWQ817 KYQ5785 KZQ232 LAQ819 LBQ822 LCQ760 LIQ347 LKQ854 LRQ1014 LSQ1013 LTQ37 LUQ32 LVQ211 LYQ1016 MAQ1028
        MCQ235 MDQ217 MEQ236 MFQ126125 MGQ1019 MHQ709 MKQ221 MLQ912 MMQ836 MNQ711 MOQ14773 MPQ16644 MQQ17054 MRQ1025 MSQ13353 MTQ233
        MUQ1027 MVQ826 MWQ1020 MXQ96 MYQ833 MZQ1029 NAQ1030 NCQ33788 NEQ1032 NFQ31057 NGQ1033 NIQ811 NLQ55 NOQ20 NPQ837 NRQ697
        NUQ34020 NZQ664 OMQ842 PAQ804 PCQ129237 PEQ419 PFQ30971 PGQ691 PHQ928 PKQ843 PLQ36 PMQ34617 PNQ35672 PRQ1183 PSQ219060 PTQ45
        PWQ695 PYQ733 QAQ846 REQ17070 ROQ218 RSQ403 RUQ159 RWQ1037 SAQ851 SBQ685 SCQ1042 SDQ1049 SEQ34 SGQ334 SHQ192184 SIQ215
        SJQ842829 SKQ214 SLQ1044 SMQ238 SNQ1041 SOQ1045 SRQ730 SSQ958 STQ1039 SUQ15180 SVQ792 SXQ26273 SYQ858 SZQ1050 TAQ34625512 TCQ18221
        TDQ657 TFQ129003 TGQ945 THQ869 TJQ863 TKQ36823 TLQ574 TMQ874 TNQ948 TOQ678 TRQ43 TTQ754 TVQ672 TWQ865 TZQ924 UAQ212
        UGQ1036 UMQ16645 USQ30 UYQ77 UZQ265 VAQ237 VCQ757 VEQ717 VGQ25305 VIQ11703 VNQ881 VUQ686 WFQ35555 WSQ683 XCQ33946 XGQ16957
        XKQ1246 YEQ805 YTQ17063 YUQ36704 ZAQ258 ZMQ953 ZWQ954
        """.split(whereSeparator: \.isWhitespace).map { (String($0.prefix(2)), String($0.dropFirst(2))) })
}
