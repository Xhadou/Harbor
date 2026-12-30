package app.harbor.core.browse

import app.harbor.tv.Meta

/* Generated from FixedFilms.swift. */

/** A list of films that ships with the app: "imdb id|year|title" a line. */
class FixedFilms(list: List<String>, val pageSize: Int) {
    val films: List<Meta> by lazy {
        list.flatMap { it.split('\n') }.filter { it.isNotEmpty() }.map { line ->
            val p = line.split('|', limit = 3)
            Meta(
                id = p[0], type = "movie", name = p[2], poster = "https://images.metahub.space/poster/small/${p[0]}/img",
                background = "https://images.metahub.space/background/medium/${p[0]}/img",
                releaseInfo = p[1].takeIf { it.isNotBlank() }, imdb_id = p[0],
            )
        }
    }

    fun page(page: Int): List<Meta> = films.page(page, pageSize)
}

/** The `n`th page of a list held whole (list-pager.ts), from 1. */
fun <T> List<T>.page(n: Int, size: Int): List<T> {
    val start = (n - 1) * size
    return if (n > 0 && start < this.size) subList(start, minOf(start + size, this.size)) else emptyList()
}

/** The well-known black-and-white films, best known first: TMDB has no filter for them. */
object BlackAndWhite {
    val films: FixedFilms = FixedFilms(listOf(blackAndWhite0, blackAndWhite1, blackAndWhite2, blackAndWhite3), 40)
}

private const val blackAndWhite0 = """
tt0034583|1942|Casablanca
tt0108052|1993|Schindler's List
tt0033467|1941|Citizen Kane
tt0032553|1940|The Great Dictator
tt0053291|1959|Some Like It Hot
tt0054215|1960|Psycho
tt0050083|1957|12 Angry Men
tt0047478|1954|Seven Samurai
tt1655442|2011|The Artist
tt0057012|1964|Dr. Strangelove
tt0015648|1925|Battleship Potemkin
tt0038650|1946|It's a Wonderful Life
tt0046250|1953|Roman Holiday
tt0017136|1927|Metropolis
tt0042192|1950|All About Eve
tt0040522|1948|Bicycle Thieves
tt0050976|1957|The Seventh Seal
tt0032976|1940|Rebecca
tt0041959|1949|The Third Man
tt0042876|1950|Rashomon
tt0401792|2005|Sin City
tt0020629|1930|All Quiet on the Western Front
tt0043014|1950|Sunset Boulevard
tt0047296|1954|On the Waterfront
tt0056801|1963|8½
tt0013442|1922|Nosferatu
tt0021749|1931|City Lights
tt0027977|1936|Modern Times
tt0045793|1953|From Here to Eternity
tt0053779|1960|La Dolce Vita
tt0081398|1980|Raging Bull
tt0025316|1934|It Happened One Night
tt0050986|1957|Wild Strawberries
tt0004972|1915|The Birth of a Nation
tt0053604|1960|The Apartment
tt0012349|1921|The Kid
tt0015864|1925|The Gold Rush
tt0080678|1980|The Elephant Man
tt0018578|1927|Wings
tt0024216|1933|King Kong
tt0033729|1941|How Green Was My Valley
tt0053198|1959|The 400 Blows
tt0022958|1932|Grand Hotel
tt0044706|1952|High Noon
tt0063350|1968|Night of the Living Dead
tt0019729|1929|The Broadway Melody
tt0036868|1946|The Best Years of Our Lives
tt0044081|1951|A Streetcar Named Desire
tt0053472|1960|Breathless
tt0079522|1979|Manhattan
tt6155172|2018|Roma
tt0033870|1941|The Maltese Falcon
tt0037884|1945|The Lost Weekend
tt0047437|1954|Sabrina
tt0021746|1931|Cimarron
tt0035093|1942|Mrs. Miniver
tt0074486|1977|Eraserhead
tt0018037|1927|The Jazz Singer
tt0018773|1928|The Circus
tt0021884|1931|Frankenstein
tt0022100|1931|M
tt0026029|1935|The 39 Steps
tt0031971|1939|Stagecoach
tt0041113|1950|All the King's Men
tt0050825|1957|Paths of Glory
tt0055630|1961|Yojimbo
tt0056197|1962|The Longest Day
tt0010323|1920|The Cabinet of Dr. Caligari
tt0027698|1936|The Great Ziegfeld
tt0036872|1944|Going My Way
tt0048356|1955|Marty
tt0050783|1957|Nights of Cabiria
tt0054749|1960|Two Women
tt0029146|1937|The Life of Emile Zola
tt0032551|1940|The Grapes of Wrath
tt0036775|1944|Double Indemnity
tt0057831|1964|Zorba the Greek
tt0109707|1994|Ed Wood
tt0021814|1931|Dracula
tt0023876|1933|Cavalcade
tt0030993|1938|You Can't Take It With You
tt0036342|1943|Shadow of a Doubt
tt0038787|1946|Notorious
tt0043924|1951|A Place in the Sun
tt0044837|1952|Limelight
tt0047034|1954|Godzilla
tt0072431|1974|Young Frankenstein
tt0006864|1916|Intolerance
tt0017925|1926|The General
tt0018455|1927|Sunrise: A Song of Two Humans
tt0029947|1938|Bringing Up Baby
tt0036855|1944|Gaslight
tt0038109|1945|Spellbound
tt0061184|1966|Who's Afraid of Virginia Woolf?
tt0023969|1933|Duck Soup
tt0029850|1938|Alexander Nevsky
tt0030341|1938|The Lady Vanishes
tt0032904|1940|The Philadelphia Story
tt0039416|1947|Gentleman's Agreement
tt0040416|1948|Hamlet
tt0040897|1948|The Treasure of the Sierra Madre
tt0042208|1950|The Asphalt Jungle
tt0044741|1952|Ikiru
tt0051201|1957|Witness for the Prosecution
tt0055031|1961|Judgment at Nuremberg
tt0060827|1966|Persona
tt0026778|1935|A Night at the Opera
tt0028950|1937|La Grande Illusion
tt0031679|1939|Mr. Smith Goes to Washington
tt0038890|1945|Rome, Open City
tt0038355|1946|The Big Sleep
tt0050613|1957|Throne of Blood
tt0055032|1962|Jules and Jim
tt0059527|1965|The Shop on Main Street
tt0112817|1995|Dead Man
tt2718492|2013|Ida
tt0032145|1939|Wuthering Heights
tt0044079|1951|Strangers on a Train
tt0046268|1953|The Wages of Fear
tt0048424|1955|The Night of the Hunter
tt0049406|1956|The Killing
tt0054248|1960|Rocco and His Brothers
tt0053976|1960|The Virgin Spring
tt0067328|1971|The Last Picture Show
tt0109445|1994|Clerks
tt1149362|2009|The White Ribbon
tt0019760|1929|Man with a Movie Camera
tt0021571|1930|Earth
tt0020697|1930|The Blue Angel
tt0022286|1931|The Public Enemy
tt0034248|1941|Suspicion
tt0037674|1945|Children of Paradise
tt0037913|1945|Mildred Pierce
tt0038559|1946|Gilda
tt0052893|1959|Hiroshima mon amour
tt0052077|1959|Plan 9 from Outer Space
tt0016220|1925|The Phantom of the Opera
tt0031725|1939|Ninotchka
tt0031885|1939|The Rules of the Game
tt0048473|1955|Pather Panchali
tt0056217|1962|The Man Who Shot Liberty Valance
tt0013427|1922|Nanook of the North
tt0019254|1928|The Passion of Joan of Arc
tt0032484|1940|Foreign Correspondent
tt0036377|1943|The Song of Bernadette
tt0037382|1944|To Have and Have Not
tt0037558|1945|Brief Encounter
tt0038913|1946|Shoeshine
tt0039628|1947|Miracle on 34th Street
tt0039631|1947|Monsieur Verdoux
tt0042276|1950|Born Yesterday
tt0049366|1956|Invasion of the Body Snatchers
tt0051808|1958|The Hidden Fortress
tt0052311|1958|Touch of Evil
tt0054997|1961|The Hustler
tt0090967|1986|Down by Law
tt0113247|1995|La Haine
tt0243133|2001|The Man Who Wasn't There
tt0018379|1927|Seventh Heaven
tt0023427|1932|Scarface
tt0023245|1932|The Mummy
tt0030287|1938|Jezebel
tt0032599|1940|His Girl Friday
tt0035575|1942|Yankee Doodle Dandy
tt0037008|1944|Laura
tt0042546|1950|Harvey
tt0043686|1952|Forbidden Games
tt0045274|1952|Umberto D.
tt0054632|1961|Last Year at Marienbad
tt0055824|1962|Cape Fear
tt0154506|1998|Following
tt6543652|2018|Cold War
tt12789558|2021|Belfast
tt0018217|1927|October: Ten Days That Shook the World
tt0024184|1933|The Invisible Man
tt0026138|1935|Bride of Frankenstein
tt0027996|1936|Mr. Deeds Goes to Town
tt0028597|1937|The Awful Truth
tt0038762|1946|My Darling Clementine
tt0040724|1948|Red River
tt0043456|1951|The Day the Earth Stood Still
tt0052600|1959|Ballad of a Soldier
tt0056218|1962|The Manchurian Candidate
tt0014429|1923|Safety Last!
tt0022835|1931|Dr. Jekyll and Mr. Hyde
tt0029870|1938|Angels with Dirty Faces
tt0035446|1942|To Be or Not to Be
tt0040506|1948|Key Largo
tt0041699|1949|Stray Dog
tt0042041|1949|White Heat
tt0045555|1953|The Big Heat
tt0053619|1960|L'Avventura
tt0054599|1961|Accattone
tt0056291|1962|Knife in the Water
tt0056663|1962|My Life to Live
tt0058898|1965|Alphaville
tt0138704|1998|Pi
tt1821549|2013|Nebraska
tt10618286|2020|Mank
tt0015400|1924|The Thief of Bagdad
tt0022913|1932|Freaks
tt0024844|1934|L'Atalante
tt0032943|1940|Pride and Prejudice
tt0035140|1942|Now, Voyager
tt0036613|1944|Arsenic and Old Lace
tt0040525|1947|The Lady from Shanghai
tt0043338|1951|Ace in the Hole
tt0044391|1952|The Bad and the Beautiful
tt0045296|1952|Viva Zapata!
tt0052080|1958|Ashes and Diamonds
tt0054130|1961|La Notte
tt0055256|1961|One, Two, Three
tt0055184|1961|The Misfits
tt0055499|1961|Through a Glass Darkly
tt0056687|1962|What Ever Happened to Baby Jane?
tt0004189|1914|Kid Auto Races at Venice
tt0014624|1923|A Woman of Paris
tt0015361|1925|Strike
tt0017075|1927|The Lodger: A Story of the London Fog
tt0019071|1928|The Last Command
tt0021079|1931|Little Caesar
tt0025878|1934|The Thin Man
tt0027125|1935|Top Hat
tt0034240|1942|Sullivan's Travels
tt0035567|1942|Woman of the Year
tt0043809|1951|Miracle in Milan
tt0048641|1955|Smiles of a Summer Night
tt0051207|1956|The Wrong Man
tt0050658|1957|Love in the Afternoon
tt0052861|1959|The Great War
tt0057565|1963|High and Low
tt0058715|1964|The Gospel According to St. Matthew
tt0070510|1973|Paper Moon
tt7984734|2019|The Lighthouse
tt0011237|1920|The Golem: How He Came into the World
tt0015881|1924|Greed
tt0021156|1930|Morocco
tt0023042|1932|I Am a Fugitive from a Chain Gang
tt0023458|1932|Shanghai Express
tt0026174|1935|Captain Blood
tt0026529|1935|The Informer
tt0028691|1937|Captains Courageous
tt0031385|1939|Goodbye, Mr. Chips
tt0033045|1940|The Shop Around the Corner
tt0034167|1941|Sergeant York
tt0033836|1941|The Little Foxes
tt0034398|1941|The Wolf Man
tt0035015|1942|The Magnificent Ambersons
tt0037017|1944|Lifeboat
tt0038574|1946|Great Expectations
tt0039694|1947|The Paradine Case
tt0040979|1948|Drunken Angel
tt0041090|1949|Adam's Rib
tt0043306|1951|Awaara
tt0046521|1953|I Vitelloni
tt0051036|1957|Sweet Smell of Success
tt0051525|1958|The Defiant Ones
tt0053318|1959|Suddenly, Last Summer
tt0054743|1961|The Children's Hour
tt0056119|1962|La Jetée
tt0058182|1964|A Hard Day's Night
tt0012190|1921|The Four Horsemen of the Apocalypse
tt0016039|1925|The Lost World
tt0021577|1930|L’Age d’Or
tt0022879|1932|A Farewell to Arms
tt0024034|1933|42nd Street
tt0024264|1933|Little Women
tt0031210|1939|Dark Victory
tt0033804|1941|The Lady Eve
tt0035160|1943|Ossessione
tt0036244|1943|The Ox-Bow Incident
tt0041587|1949|A Letter to Three Wives
tt0042994|1950|Stage Fright
tt0045897|1953|I Confess
tt0045943|1953|Julius Caesar
tt0051378|1958|Elevator to the Gallows
tt0052182|1958|Separate Tables
tt0057358|1963|Winter Light
tt0059712|1965|Ship of Fools
tt4285496|2015|Embrace of the Serpent
tt0009968|1919|Broken Blossoms
tt0012364|1921|The Phantom Carriage
tt0014532|1923|The Ten Commandments
tt0014646|1924|Aelita
tt0015064|1924|The Last Laugh
tt0020018|1928|In Old Arizona
tt0018806|1928|The Crowd
tt0019702|1929|Blackmail
tt0031505|1939|Jamaica Inn
tt0032653|1940|Jud Süß
tt0156524|1940|The Eternal Jew
tt0035211|1942|The Pride of the Yankees
tt0038669|1946|The Killers
tt0039302|1947|Dark Passage
tt0040369|1948|Fort Apache
tt0040806|1948|The Snake Pit
tt0040737|1949|Bitter Rice
tt0043137|1950|Winchester '73
tt0043614|1951|The Idiot
tt0045758|1953|Fear and Desire
tt0047677|1953|The Wild One
tt0046874|1954|The Country Girl
tt0048254|1955|Killer's Kiss
tt0050585|1957|Canal
tt0052216|1958|Big Deal on Madonna Street
tt0057251|1963|Lilies of the Field
tt0057611|1963|The Silence
tt0058888|1965|Red Beard
tt0059643|1965|The Saragossa Manuscript
tt0059749|1965|The Spy Who Came in from the Cold
tt0063759|1968|Hour of the Wolf
tt0071746|1974|Lenny
tt0087003|1984|Broadway Danny Rose
tt0003311|1913|Raja Harishchandra
tt0011841|1920|Way Down East
tt0015624|1925|The Big Parade
tt0016847|1926|Faust
tt0017128|1926|Mother
tt0019286|1928|Storm over Asia
tt0023551|1932|Tarzan the Ape Man
tt0024548|1933|She Done Him Wrong
tt0024966|1934|Chapaev
tt0025586|1934|Of Human Bondage
tt0028010|1936|My Man Godfrey
tt0032701|1940|The Letter
tt0032762|1940|The Mark of Zorro
tt0038348|1946|Beauty and the Beast
tt0038975|1946|The Spiral Staircase
tt0040068|1948|Abbott and Costello Meet Frankenstein
tt0044916|1952|Monkey Business
tt0046414|1953|Beat the Devil
tt0046478|1953|Ugetsu
tt0048563|1955|The Rose Tattoo
tt0048956|1956|Aparajito
tt0052415|1958|The Young Lions
tt0052654|1959|The Bridge
tt0056736|1962|Eclipse
tt0056732|1962|The Exterminating Angel
tt0011439|1920|The Mark of Zorro
tt0016641|1925|Ben-Hur: A Tale of the Christ
tt0019824|1929|The Divine Lady
tt0020641|1930|Anna Christie
tt0021165|1930|Murder!
tt0021885|1931|A Free Soul
tt0024481|1933|Queen Christina
tt0024991|1934|Cleopatra
tt0028096|1936|The Petrified Forest
tt0028944|1937|The Good Earth
tt0029942|1938|Boys Town
tt0030643|1938|Port of Shadows
tt0031762|1939|Only Angels Have Wings
tt0032155|1939|Young Mr. Lincoln
tt0033717|1941|High Sierra
tt0033922|1941|Mr. & Mrs. Smith
tt0035279|1942|Saboteur
tt0038057|1945|Scarlet Street
tt0037536|1945|The Bells of St. Mary's
tt0038854|1946|The Postman Always Rings Twice
tt0039286|1947|Crossfire
tt0039689|1947|Out of the Past
tt0039190|1947|The Bishop's Wife
tt0040137|1949|The Walls of Malapaga
tt0046487|1953|Les Vacances de Monsieur Hulot
tt0050086|1957|3:10 to Yuma
tt0050598|1957|A King in New York
tt0052572|1959|Apur Sansar
tt0056058|1962|Harakiri
tt0055910|1962|Sundays and Cybele
tt0056825|1963|America America
tt0057490|1963|The Servant
tt0058083|1964|Fail-Safe
tt0059646|1965|Repulsion
tt0060138|1966|Au Hasard Balthazar
tt0060424|1966|The Fortune Cookie
tt0012675|1921|The Sheik
tt0014142|1923|The Hunchback of Notre Dame
tt0015016|1924|The Iron Horse
tt0018192|1927|Napoléon
tt0017739|1927|The Cat and the Canary
tt0018515|1927|Two Arabian Knights
tt0019304|1928|The Racket
tt0020827|1930|The Divorcee
tt0022397|1931|Skippy
tt0024473|1933|The Private Life of Henry VIII
tt0025164|1934|The Gay Divorcee
tt0026071|1935|Anna Karenina
tt0026261|1935|Dangerous
tt0028683|1936|Camille
tt0027532|1936|Dodsworth
tt0027545|1936|Dracula's Daughter
tt0027652|1936|Fury
tt0028212|1936|Sabotage
tt0028333|1936|Swing Time
tt0029811|1937|Young and Innocent
tt0031951|1939|Son of Frankenstein
tt0031867|1939|The Roaring Twenties
tt0032671|1940|Kitty Foyle
tt0033373|1941|Ball of Fire
tt0033891|1941|Meet John Doe
tt0037469|1944|The Woman in the Window
"""

private const val blackAndWhite1 = """
tt0038991|1946|The Stranger
tt0040866|1948|La Terra Trema
tt0040536|1948|Letter from an Unknown Woman
tt0042369|1950|D.O.A.
tt0042593|1950|In a Lonely Place
tt0043332|1951|Bellissima
tt0046345|1953|Summer with Monika
tt0051758|1958|I Want to Live!
tt0051365|1958|The Magician
tt0054033|1960|The Little Shop of Horrors
tt0054452|1960|The Truth
tt0055895|1962|Days of Wine and Roses
tt0056512|1962|Il sorpasso
tt0056215|1962|Mamma Roma
tt0058604|1964|I Am Cuba
tt0058700|1964|The Last Man on Earth
tt0059575|1964|The Pawnbroker
tt0061809|1967|In Cold Blood
tt0069687|1974|Alice in the Cities
tt0081554|1980|Stardust Memories
tt0144201|1999|Girl on the Bridge
tt0473753|2005|Angel-A
tt0191323|1911|Defence of Sevastopol
tt0004311|1914|The Masquerader
tt0004707|1914|Tillie's Punctured Romance
tt0004936|1915|The Bank
tt0006333|1916|20,000 Leagues Under the Sea
tt0013086|1922|Dr. Mabuse the Gambler
tt0013257|1922|Häxan
tt0018526|1927|Underworld
tt0019421|1928|Steamboat Bill Jr.
tt0019429|1928|Street Angel
tt0019130|1928|The Man Who Laughs
tt0021594|1931|Alam Ara
tt0023622|1932|Trouble in Paradise
tt0024240|1933|Lady for a Day
tt0024353|1933|Morning Glory
tt0025452|1934|The Man Who Knew Too Much
tt0026643|1935|The Lives of a Bengal Lancer
tt0027300|1936|Anthony Adverse
tt0028313|1936|The Story of Louis Pasteur
tt0028772|1937|A Day at the Races
tt0029604|1937|Stage Door
tt0029855|1938|Algiers
tt0030947|1938|Volga-Volga
tt0031225|1939|Destry Rides Again
tt0031448|1939|The Hound of the Baskervilles
tt0031455|1939|The Hunchback of Notre Dame
tt0033253|1940|The Westerner
tt0033553|1941|Dr. Jekyll and Mr. Hyde
tt0036400|1943|Sanshiro Sugata
tt0036172|1943|The More the Merrier
tt0041163|1950|Battleground
tt0042367|1950|Cyrano de Bergerac
tt0044121|1951|The Thing from Another World
tt0046435|1953|Titanic
tt0054389|1960|Shoot the Piano Player
tt0054460|1960|The Bad Sleep Well
tt0057427|1962|The Trial
tt0057694|1964|Walking the Streets of Moscow
tt0060955|1966|Seconds
tt0084654|1982|Veronika Voss
tt0421082|2007|Control
tt0007801|1917|Cleopatra
tt0012494|1921|Destiny
tt0012532|1921|Orphans of the Storm
tt0019901|1929|Woman in the Moon
tt0020960|1930|Hell's Angels
tt0020686|1930|The Big House
tt0025301|1934|Imitation of Life
tt0025464|1934|Manhattan Melodrama
tt0025862|1934|Tarzan and His Mate
tt0028231|1936|Secret Agent
tt0029957|1938|La Bête Humaine
tt0030637|1938|Pygmalion
tt0031514|1939|Le Jour Se Lève
tt0032728|1940|The Long Voyage Home
tt0035238|1942|Random Harvest
tt0035417|1942|The Talk of the Town
tt0035753|1943|Le Corbeau
tt0036126|1943|Madame Curie
tt0036443|1943|Titanic
tt0036515|1943|Watch on the Rhine
tt0037280|1944|Since You Went Away
tt0037515|1945|And Then There Were None
tt0037988|1945|The Picture of Dorian Gray
tt0038873|1946|The Razor's Edge
tt0039040|1946|To Each His Own
tt0039335|1947|A Double Life
tt0040823|1948|Sorry, Wrong Number
tt0040636|1948|The Naked City
tt0041546|1949|Kind Hearts and Coronets
tt0047445|1954|Sansho the Bailiff
tt0049291|1956|The Harder They Fall
tt0053137|1959|On the Beach
tt0055798|1962|Birdman of Alcatraz
tt0057869|1964|Bande à part
tt0059170|1965|Faster, Pussycat! Kill! Kill!
tt0003923|1914|The Face on the Bar Room Floor
tt0005078|1915|The Cheat
tt0015224|1924|Peter Pan
tt0018066|1927|The End of St. Petersburg
tt0019553|1927|The Way of All Flesh
tt0018742|1928|The Cameraman
tt0019257|1928|The Patriot
tt0020112|1929|The Love Parade
tt0021635|1931|Bad Girl
tt0021890|1931|The Front Page
tt0156078|1933|Der Sieg des Glaubens
tt0026714|1935|A Midsummer Night's Dream
tt0026266|1935|David Copperfield
tt0028203|1936|Romeo and Juliet
tt0028216|1936|San Francisco
tt0028773|1937|Dead End
tt0030418|1938|Marie Antoinette
tt0029995|1938|The Citadel
tt0032080|1939|Union Pacific
tt0033238|1940|Waterloo Bridge
tt0034587|1942|Cat People
tt0036983|1944|The Keys of the Kingdom
tt0038823|1946|Paisà
tt0038988|1946|The Strange Love of Martha Ivers
tt0040338|1948|The Fallen Idol
tt0040765|1948|The Search
tt0042832|1950|Panic in the Streets
tt0042531|1950|The Gunfighter
tt0044314|1952|5 Fingers
tt0044509|1952|Come Back, Little Sheba
tt0044000|1952|The White Sheik
tt0048198|1955|I Live in Fear
tt0048393|1955|Mr. Arkadin
tt0048452|1955|Ordet
tt0048554|1955|Revenge of the Creature
tt0048918|1956|1984
tt0051077|1957|The Three Faces of Eve
tt0052708|1959|The Cousins
tt0057935|1964|Charulata
tt0061132|1966|The Hawks and the Sparrows
tt0452624|2006|The Good German
tt2347569|2012|Frances Ha
tt0009878|1919|Different from the Others
tt0013140|1922|Foolish Wives
tt0013556|1922|Robin Hood
tt0016230|1925|The Pleasure Garden
tt0018097|1927|London After Midnight
tt0019344|1928|Sadie Thompson
tt0019630|1929|Alibi
tt0018737|1929|Pandora's Box
tt0019993|1929|The Hollywood Revue of 1929
tt0021148|1930|Min and Bill
tt0023196|1931|Mata Hari
tt0023303|1932|One Hour with You
tt0023649|1932|Vampyr
tt0023694|1932|White Zombie
tt0024025|1933|Flying Down to Rio
tt0024865|1934|The Barretts of Wimpole Street
tt0024894|1934|The Black Cat
tt0025746|1934|The Scarlet Empress
tt0025948|1934|Viva Villa!
tt0027459|1936|Come and Get It
tt0029047|1937|In Old Chicago
tt0029217|1937|Marked Woman
tt0031398|1939|Gunga Din
tt0032143|1939|The Women
tt0033712|1941|Here Comes Mr. Jordan
tt0034862|1942|Holiday Inn
tt0035884|1943|Five Graves to Cairo
tt0036027|1943|I Walked with a Zombie
tt0037638|1945|Detour
tt0039871|1947|One Wonderful Sunday
tt0041239|1949|Champion
tt0040497|1949|Jour de Fête
tt0041604|1950|Love Happy
tt0043386|1952|Casque d'Or
tt0046451|1954|Grisbi
tt0047573|1954|Them!
tt0048127|1955|Godzilla Raids Again
tt0047876|1955|Il bidone
tt0049259|1956|Gervaise
tt0049778|1956|Somebody Up There Likes Me
tt0050330|1957|The Lower Depths
tt0050782|1957|White Nights
tt0051818|1958|King Creole
tt0053856|1959|General Della Rovere
tt0053946|1960|Inherit the Wind
tt0054407|1960|The Hole
tt0055018|1961|The Innocents
tt0169828|1964|Father of a Soldier
tt0059825|1964|The Train
tt0060161|1966|Beware of the Car
tt0059776|1966|The Round-Up
tt6763252|2017|The Captain
tt1318517|2018|The Man Who Killed Don Quixote
tt1667354|2019|The Painted Bird
tt12676326|2021|Malcolm & Marie
tt14812496|2023|The Challenge
tt10236164|2024|The Girl with the Needle
tt31688586|2025|Nouvelle Vague
tt0011541|1920|One Week
tt0014341|1923|Our Hospitality
tt0014538|1923|Three Ages
tt0016127|1926|The Mountain Eagle
tt0017416|1926|The Son of the Sheik
tt0018528|1927|The Unknown
tt0022599|1931|À Nous la Liberté
tt0021815|1931|Dracula
tt0021730|1931|The Champ
tt0023814|1932|The Bitter Tea of General Yen
tt0023238|1932|The Most Dangerous Game
tt0023293|1932|The Old Dark House
tt0023563|1933|The Testament of Dr. Mabuse
tt0025601|1934|One Night of Love
tt0026056|1935|Alice Adams
tt0026205|1935|China Seas
tt0027260|1936|After the Thin Man
tt0027438|1936|The Charge of the Light Brigade
tt0031742|1939|Of Mice and Men
tt0029284|1940|My Favorite Wife
tt0034272|1941|That Hamilton Woman
tt0033677|1941|The Great Lie
tt0034946|1942|Kings Row
tt0036022|1943|The Human Comedy
tt0040367|1948|A Foreign Affair
tt0040098|1948|Anna Karenina
tt0042788|1950|Night and the City
tt0041931|1950|Stromboli
tt0045251|1951|Othello
tt0044357|1953|Angel Face
tt0047898|1955|Bride of the Monster
tt0048613|1955|Shree 420
tt0051994|1958|A Night to Remember
tt0052017|1958|Brink of Life
tt0051390|1958|Cairo Station
tt0051792|1958|Jalsaghar
tt0052961|1959|Kapò
tt0051983|1959|Nazarín
tt0054443|1960|Village of the Damned
tt0056389|1962|The Four Days of Naples
tt0057058|1963|The Fire Within
tt0058275|1964|Lemonade Joe
tt0058458|1964|The Soft Skin
tt0059012|1965|Chimes at Midnight
tt0060675|1966|Masculin Féminin
tt0062952|1968|Faces
tt0063611|1968|Shame
tt0086551|1983|Confidentially Yours
tt0111341|1994|Sátántangó
tt3385524|2018|Stan and Ollie
tt10095582|2021|The Tragedy of Macbeth
tt0015163|1924|The Navigator
tt0016884|1926|Flesh and the Devil
tt0017743|1927|Chang
tt0017822|1927|The Dove
tt0019788|1929|Coquette
tt0019823|1929|Disraeli
tt0020142|1929|The Manxman
tt0021310|1930|Romance
tt0021622|1931|Arrowsmith
tt0022158|1931|Monkey Business
tt0023395|1931|Rich and Strange
tt0022074|1931|The Smiling Lieutenant
tt0022698|1932|Blonde Venus
tt0024610|1933|State Fair
tt0024593|1933|The Son of Kong
tt0027884|1936|Libeled Lady
tt0029808|1937|You Only Live Once
tt0029852|1938|Alexander's Ragtime Band
tt0031593|1939|Love Affair
tt0031022|1939|The Adventures of Sherlock Holmes
tt0032194|1940|All This, and Heaven Too
tt0032881|1940|Our Town (1940 film)
tt0033627|1941|49th Parallel
tt0033774|1941|Johnny Eager
tt0034415|1941|Ziegfeld Girl
tt0034428|1942|Across the Pacific
tt0034891|1942|In Which We Serve
tt0035317|1942|Sherlock Holmes and the Secret Weapon
tt0036969|1943|Jane Eyre
tt0036323|1943|Sahara
tt0036241|1943|The Outlaw
tt0036431|1943|This Land Is Mine
tt0036931|1944|House of Frankenstein
tt0037094|1944|Mr. Skeffington
tt0036947|1944|The Most Beautiful
tt0038777|1946|A Night in Casablanca
tt0038675|1946|Crisis
tt0038369|1946|The Blue Dahlia
tt0039370|1947|The Farmer's Daughter
tt0040558|1948|Macbeth
tt0041386|1949|The Fountainhead
tt0043526|1951|Father's Little Dividend
tt0044502|1952|Clash by Night
tt0045112|1952|The Life of Oharu
tt0046159|1953|Bread, Love and Dreams
tt0045361|1953|Él
tt0045848|1953|Sawdust and Tinsel
tt0046511|1954|Journey to Italy
tt0047313|1954|The Gold of Naples
tt0048394|1955|Death of a Cyclist
tt0050539|1957|The Incredible Shrinking Man
tt0051380|1958|Attack of the 50 Foot Woman
tt0054310|1960|Sink the Bismarck!
tt0055093|1961|Lola
tt0055153|1961|Mother Joan of the Angels
tt0056322|1962|O Pagador de Promessas
tt0057495|1963|Shock Corridor
tt0058249|1964|Diary of a Chambermaid
tt0058126|1964|Hamlet
tt0059798|1965|A Thousand Clowns
tt0059311|1966|Incubus
tt0062271|1966|The Birds, the Bees and the Italians
tt1316540|2011|The Turin Horse
tt2328813|2013|Hard to Be a God
tt5814592|2017|The Party
tt10796286|2020|Dear Comrades
tt0003419|1913|The Student of Prague
tt0014972|1924|He Who Gets Slapped
tt0015841|1925|The Freshman
tt0018033|1927|It
tt0018054|1927|The King of Kings
tt0018328|1927|The Ring
tt0019611|1927|Zvenigora
tt0019412|1928|Speedy
tt0019415|1928|Spies
tt0019585|1928|The Wind
tt0019959|1929|Hallelujah!
tt0021015|1929|Juno and the Paycock
tt0019777|1929|The Cocoanuts
tt0020640|1930|Animal Crackers
tt0020691|1930|The Big Trail
tt0021800|1931|Dishonored
tt0021739|1931|La Chienne
tt0022458|1931|Tabu: A Story of the South Seas
tt0022386|1931|The Sin of Madelon Claudet
tt0023027|1932|Horse Feathers
tt0024601|1933|Sons of the Desert
tt0024803|1933|Zero for Conduct
tt0025946|1934|Jolly Fellows
tt0027515|1936|Desire
tt0028739|1937|Conquest
tt0029132|1937|Lenin in October
tt0029442|1937|The Prisoner of Zenda
tt0032818|1940|The Mummy's Hand
tt0034328|1941|Two-Faced Woman
tt0034786|1942|The Ghost of Frankenstein
tt0036376|1943|Son of Dracula
tt0037793|1945|House of Dracula
tt0038268|1945|Sanshiro Sugata Part II
tt0039004|1946|La Symphonie Pastorale
tt0039536|1947|Kiss of Death
tt0040766|1947|Secret Beyond the Door
tt0040872|1948|They Live by Night
tt0041268|1949|Criss Cross
tt0042530|1950|Gun Crazy
tt0042906|1950|La Ronde
tt0042477|1950|The Flowers of St. Francis
tt0042619|1951|Diary of a Country Priest
tt0043567|1951|Miss Julie
tt0043652|1951|One Summer of Happiness
tt0044060|1951|Summer Interlude
tt0213381|1952|Duck and Cover
tt0043511|1952|Europe '51
tt0045205|1952|Sudden Fear
tt0045920|1953|It Came from Outer Space
tt0047795|1955|Abbott and Costello Meet the Mummy
tt0047990|1955|Devdas
tt0048191|1955|I'll Cry Tomorrow
tt0047216|1955|Miracle of Marcelino
tt0048696|1955|Tarantula
tt0050487|1957|A Hatful of Rain
tt0050850|1957|Gates of Paris
tt0051404|1958|Le Beau Serge
tt0053270|1958|Shadows
tt0052832|1959|The Fugitive Kind
tt0054413|1960|Everybody Go Home
tt0054326|1960|Sons and Lovers
tt0055320|1961|Il Posto
tt0054426|1961|The Long Absence
tt0055830|1962|Carnival of Souls
tt0054821|1962|Le Doulos
tt0057344|1963|Any Number Can Win
tt0062322|1964|Dry Summer
tt0058138|1964|Gertrud
tt0058213|1964|Hush... Hush, Sweet Charlotte
tt0059719|1965|Simon of the Desert
tt0061996|1967|Mouchette
tt0091759|1986|Dead Man's Letters
tt0103905|1992|Man Bites Dog
tt5843990|2016|The Woman Who Left
tt0012752|1921|The Three Musketeers
tt0016332|1925|Seven Chances
tt0016654|1926|The Black Pirate
tt0018505|1927|Bed and Sofa
tt0017668|1927|Berlin: Symphony of a Metropolis
tt0017825|1927|Downhill
tt0018429|1927|Sorrell and Son
tt0018051|1927|The Kid Brother
tt0018129|1927|The Magic Flame
tt0018389|1928|A Ship Comes In
tt0021409|1930|Under the Roofs of Paris
"""

private const val blackAndWhite2 = """
tt0022183|1931|Mädchen in Uniform
tt0022289|1931|Road to Life
tt0023285|1932|Number Seventeen
tt0023382|1932|Red Dust
tt0023470|1932|The Sign of the Cross
tt0023775|1933|Baby Face
tt0024069|1933|Gold Diggers of 1933
tt0025671|1934|Lieutenant Kijé
tt0025493|1934|The Merry Widow
tt0025919|1934|Twentieth Century
tt0028420|1936|Circus
tt0027948|1936|Mary of Scotland
tt0028356|1936|These Three
tt0028872|1937|Fire Over England
tt0029192|1937|Make Way for Tomorrow
tt0030241|1938|Holiday
tt0031564|1939|Lenin in 1918
tt0032007|1939|Tarzan Finds a Son!
tt0032273|1940|Boom Town
tt0032554|1940|The Great McGinty
tt0033722|1941|Hold Back the Dawn
tt0035085|1942|Moscow Strikes Back
tt0035262|1942|Road to Morocco
tt0035019|1942|The Major and the Minor
tt0035169|1942|The Palm Beach Story
tt0035665|1943|Batman
tt0036506|1943|Day of Wrath
tt0035899|1943|Frankenstein Meets the Wolf Man
tt0037054|1944|María Candelaria
tt0037166|1944|Passage to Marseille
tt0038259|1944|The Woman in Green
tt0038235|1945|A Walk in the Sun
tt0037547|1945|Blood on the Sun
tt0037800|1945|I Know Where I'm Going!
tt0038107|1945|The Southerner
tt0038494|1946|Dressed to Kill
tt0168269|1947|Cinderella
tt0039437|1947|Green Dolphin Street
tt0040202|1948|Call Northside 777
tt0041571|1948|Ladies of the Chorus
tt0041859|1949|The Set-Up
tt0042296|1950|Caged
tt0041719|1950|Orpheus
tt0043606|1951|Cops and Robbers
tt0043461|1951|The Desert Fox: The Story of Rommel
tt0044937|1952|My Cousin Rachel
tt0044572|1952|Two Cents Worth of Hope
tt0046187|1953|Pickup on South Street
tt0045554|1953|Welcome Mr. Marshall!
tt0047542|1954|Suddenly
tt0048272|1955|Dreams
tt0047821|1955|Le Amiche
tt0047878|1955|The Big Combo
tt0047985|1955|The Desperate Hours
tt0049006|1956|Beyond a Reasonable Doubt
tt0048977|1956|The Bad Seed
tt0051087|1957|The Tin Star
tt0052278|1958|Teacher's Pet
tt0053772|1960|The Devil's Eye
tt0053746|1960|The Lady with the Dog
tt0056196|1962|Long Day's Journey into Night
tt0057323|1963|I mostri
tt0057261|1963|Lord of the Flies
tt0057277|1963|Mahanagar
tt0056945|1963|The Organizer
tt0056917|1964|Greed in the Sun
tt0058430|1964|Onibaba
tt0059573|1965|A Patch of Blue
tt0060545|1965|I Knew Her Well
tt0070861|1973|Only "Old Men" Are Going Into Battle
tt0070359|1996|The Mother and the Whore
tt7342838|2018|Summertime
tt0002445|1913|Quo Vadis
tt0003625|1914|Anna Karenina
tt0005339|1915|A Fool There Was
tt0008395|1918|Father Sergius
tt0011387|1920|The Last of the Mohicans
tt0012763|1921|Tol'able David
tt0013450|1922|Oliver Twist
tt0014945|1924|Girl Shy
tt0015167|1924|The Extraordinary Adventures of Mr. West in the Land of the Bolsheviks
tt0015758|1925|Don Q, Son of Zorro
tt0015842|1925|Joyless Street
tt0017463|1926|3 Bad Men
tt0017843|1927|Easy Virtue
tt0017806|1927|The Devil Dancer
tt0018756|1928|Champagne
tt0019237|1928|Our Dancing Daughters
tt0019451|1928|Tempest
tt0018839|1928|The Docks of New York
tt0018876|1928|The Farmer's Wife
tt0019217|1928|The Noose
tt0020499|1929|Thunderbolt
tt0021322|1930|The Royal Family of Broadway
tt0021826|1931|East Lynne
tt0021818|1931|The Threepenny Opera
tt0079020|1932|¡Que viva México!
tt0022756|1932|¡Que viva México!
tt0024188|1932|Island of Lost Souls
tt0023249|1932|Murders in the Rue Morgue
tt0023686|1932|What Price Hollywood?
tt0023753|1933|Alice in Wonderland
tt0023940|1933|Design for Living
tt0023948|1933|Dinner at Eight
tt0024852|1934|Babes in Toyland
tt0025272|1934|The House of Rothschild
tt0025423|1934|The Lost Patrol
tt0027075|1935|A Tale of Two Cities
tt0026040|1935|Aerograd
tt0026768|1935|Naughty Marietta
tt0026942|1935|Roberta
tt0027630|1936|Follow the Fleet
tt0028358|1936|Things to Come
tt0028575|1937|Angel
tt0029516|1937|Saratoga
tt0029030|1937|The Hurricane
tt0030848|1938|Test Pilot
tt0031066|1939|Babes in Arms
tt0032162|1939|The Golden Key
tt0033149|1940|They Drive by Night
tt0034399|1941|A Woman's Face
tt0034012|1941|Penny Serenade
tt0034881|1942|I Married a Witch
tt0035966|1943|Hangmen Also Die!
tt0036277|1943|Princess O'Rourke
tt0037101|1944|Murder, My Sweet
tt0036260|1944|Phantom Lady
tt0036914|1944|Torment
tt0038213|1945|The Valley of Decision
tt0038160|1945|They Were Expendable
tt0039017|1946|Terror by Night
tt0038455|1946|The Dark Mirror
tt0039305|1947|Dead Reckoning
tt0040366|1948|Force of Evil
tt0189219|1948|Spring in a Small Town
tt0040674|1948|The Last Stage
tt0041172|1949|Beyond the Forest
tt0041257|1949|Come to the Stable
tt0042179|1950|Abbott and Costello in the Foreign Legion
tt0042625|1950|Justice Is Done
tt0042463|1950|The Fireball
tt0042727|1950|The Men
tt0043048|1950|To Joy
tt0043459|1951|Decision Before Dawn
tt0043560|1951|Fourteen Hours
tt0044876|1951|The Man in the White Suit
tt0044331|1952|Affair in Trinidad
tt0044486|1952|Carrie
tt0044863|1952|Macao
tt0045186|1952|The Star
tt0045693|1953|Do Bigha Zamin
tt0045877|1953|The Hitch-Hiker
tt0049783|1956|The Forty-First
tt0050371|1957|A Face in the Crowd
tt0053176|1959|Night Train
tt0053765|1960|Devi
tt0054377|1960|Testament of Orpheus
tt0053764|1960|The Ninth Circle
tt0054225|1961|Girl with a Suitcase
tt0055205|1961|Murder, She Said
tt0055972|1962|Experiment in Terror
tt0055399|1962|Salvatore Giuliano
tt0059616|1962|The Trial of Joan of Arc
tt0057286|1963|Hands Over the City
tt0058564|1964|Seduced and Abandoned
tt0058500|1964|The Pumpkin Eater
tt0058997|1965|Bunny Lake Is Missing
tt0059619|1965|Fists in the Pocket
tt0059448|1965|Mirage
tt0059585|1965|The First Teacher
tt0060453|1966|Georgy Girl
tt0060625|1966|Lenin in Poland
tt0061537|1967|The Red and the White
tt1194238|2009|Polytechnique
tt5208216|2017|Wonderstruck
tt27722543|2023|Green Border
tt0127962|1903|Life and Passion of the Christ
tt0004181|1914|Judith of Bethulia
tt0006568|1916|A Daughter of the Gods
tt0212633|1916|A Life for a Life
tt0009682|1918|Tarzan of the Apes
tt0010040|1919|Daddy-Long-Legs
tt0011130|1920|Dr. Jekyll and Mr. Hyde
tt0011193|1920|The Flapper
tt0011348|1920|The Head of Janus
tt0011565|1920|The Penalty
tt0011870|1920|Within Our Gates
tt0013741|1922|The Loves of Pharaoh
tt0014137|1923|Hollywood
tt0013951|1923|The Covered Wagon
tt0014109|1924|The Saga of Gosta Berling
tt0016004|1925|Lady Windermere's Fan
tt0016049|1925|Luch Smerti
tt0016559|1925|The Tailor from Torzhok
tt0017378|1926|The Overcoat
tt0017765|1927|College
tt0018253|1927|The Patent Leather Kid
tt0018945|1928|Glorious Betsy
tt0020126|1929|Madame X
tt0019722|1929|The Bridge of San Luis Rey
tt0020451|1929|The General Line
tt0020620|1930|Abraham Lincoln
tt0021268|1930|St. Jorgen's Day
tt0020815|1930|The Dawn Patrol
tt0022017|1931|Comradeship
tt0022268|1931|Platinum Blonde
tt0022395|1931|The Skin Game
tt0022495|1931|Trader Horn
tt0023104|1932|Kuhle Wampe or Who Owns the World?
tt0023158|1932|Love Me Tonight
tt0023369|1932|Rain
tt0023374|1932|Rasputin and the Empress
tt0023488|1932|Smilin' Through
tt0021331|1932|The Blood of a Poet
tt0023794|1933|Berkeley Square
tt0024028|1933|Footlight Parade
tt0024402|1933|The Patriots
tt0025124|1934|Flirtation Walk
tt0025238|1934|Here Comes the Navy
tt0024816|1934|The Affairs of Cellini
tt0026955|1935|Ruggles of Red Gap
tt0027073|1935|Tag der Freiheit: Unsere Wehrmacht
tt0026276|1935|The Devil Is a Woman
tt0028249|1936|Show Boat
tt0028345|1936|Tarzan Escapes
tt0029347|1937|One Hundred Men and a Girl
tt0029929|1938|Bluebeard's Eighth Wife
tt0030149|1938|Four Daughters
tt0031088|1939|Beau Geste
tt0032050|1939|Tractor Drivers
tt0032871|1940|One Million B.C.
tt0033532|1941|The Devil and Daniel Webster
tt0036196|1943|Nasreddin in Bukhara
tt0037205|1943|Rainbow
tt0036217|1943|The North Star
tt0036782|1943|Two Soldiers
tt0037366|1944|Thirty Seconds Over Tokyo
tt0037522|1945|Back to Bataan
tt0037635|1945|Dead of Night
tt0037954|1945|Objective, Burma!
tt0037549|1945|The Body Snatcher
tt0037795|1945|The House on 92nd Street
tt0037871|1945|The Last Chance
tt0038468|1946|It Rains on Our Love
tt0038769|1946|Murderers Among Us
tt0038334|1946|The Battle of the Rails
tt0039224|1947|Brute Force
tt0039661|1947|Nightmare Alley
tt0039477|1947|The Hucksters
tt0040601|1948|The Young Guard
tt0041634|1950|Manon
tt0041746|1950|Pinky
tt0043918|1952|Little World of Don Camillo
tt0043879|1952|On Dangerous Ground
tt0044811|1952|Secrets of Women
tt0045317|1952|We're Not Married!
tt0045659|1953|The Cruel Sea
tt0046963|1954|Executive Suite
tt0047443|1954|Salt of the Earth
tt0048500|1955|A Generation
tt0048037|1955|The Criminal Life of Archibaldo de la Cruz
tt0050928|1957|Saint Joan
tt0052106|1958|The Quiet American
tt0051879|1959|Look Back in Anger
tt0053183|1959|Pork Chop Hill
tt0052786|1959|Violent Summer
tt0053643|1960|Il bell'Antonio
tt0054269|1960|Saturday Night and Sunday Morning
tt0055506|1961|A Taste of Honey
tt0054594|1961|The Absent-Minded Professor
tt0055728|1962|Advise & Consent
tt0055998|1962|Freud: The Secret Passion
tt0056636|1962|Un singe en hiver
tt0056983|1963|Dementia 13
tt0057643|1963|Not on Your Life
tt0056982|1963|Strictly Business
tt0061042|1966|Hunger
tt0063291|1968|Memories of Underdevelopment
tt0064536|1969|Katzelmacher
tt0064839|1970|Crime and Punishment
tt0065908|1970|How I Unleashed World War II
tt0065391|1970|The American Soldier
tt0083798|1982|Dead Men Don't Wear Plaid
tt0085426|1983|Le Dernier Combat
tt0112288|1995|The Addiction
tt4771932|2016|The Happiest Day in the Life of Olli Mäki
tt0000147|1897|The Corbett-Fitzsimmons Fight
tt0234636|1910|The Water Nymph
tt0002130|1911|L'Inferno
tt0003643|1914|The Avenging Conscience
tt0005960|1915|Regeneration
tt0186650|1917|The Dying Swan
tt0497639|1918|Be Silent, My Sorrow, Be Silent
tt0009150|1918|Hearts of the World
tt0010418|1919|Male and Female
tt0240464|1921|Dracula's Death
tt0014186|1923|Red Devils
tt0014416|1923|Rosita
tt0014925|1924|Forbidden Paradise
tt0014586|1924|Waxworks
tt0015959|1925|Jewish Luck
tt0017195|1925|Namus
tt0015772|1925|The Eagle
tt0017271|1926|Po Zakonu
tt0017437|1926|The Strong Man
tt0018107|1927|Love
tt0017418|1927|The Forty-First
tt0019591|1928|A Woman of Affairs
tt0019379|1928|Show People
tt0019649|1929|Arsenal
tt0019735|1929|Bulldog Drummond
tt0020475|1929|Diary of a Lost Girl
tt0020852|1930|Elstree Calling
tt0022276|1931|Possessed
tt0022718|1932|Boudu Saved from Drowning
tt0022694|1932|The Blue Light
tt0023926|1933|Dancing Lady
tt0024127|1933|Hitlerjunge Quex
tt0024368|1933|Mystery of the Wax Museum
tt0025318|1934|It's a Gift
tt0025907|1934|Treasure Island
tt0024747|1934|Waltzes from Vienna
tt0026577|1935|Carnival in Flanders
tt0026564|1935|Carnival in Flanders
tt0027478|1935|The Crime of Monsieur Lange
tt0026249|1935|The Crusades
tt0026264|1935|The Dark Angel
tt0027194|1935|Werewolf of London
tt0029080|1937|Kid Galahad
tt0029546|1937|Shall We Dance
tt0030386|1938|Love Finds Andy Hardy
tt0029842|1938|The Adventures of Marco Polo
tt0031047|1939|Another Thin Man
tt0032349|1940|Comrade X
tt0032993|1940|Road to Singapore
tt0033038|1940|Seven Sinners
tt0032234|1940|The Bank Dick
tt0033226|1940|Virginia City
tt0034274|1941|That Uncertain Feeling
tt0033388|1941|The Big Store
tt0034277|1941|They Died with Their Boots On
tt0034297|1941|Tobacco Road
tt0035318|1942|Sherlock Holmes and the Voice of Terror
tt0035415|1942|Tales of Manhattan
tt0033874|1942|The Man Who Came to Dinner
tt0034478|1942|The Murderer Lives at Number 21
tt0035369|1942|The Spoilers
tt0035432|1942|This Gun for Hire
tt0035530|1942|Wake Island
tt0035959|1943|A Guy Named Joe
tt0035616|1943|Air Force
tt0036341|1943|The Seventh Victim
tt0037096|1944|Mrs. Parkington
tt0037135|1944|None but the Lonely Heart
tt0036733|1944|The Curse of the Cat People
tt0037098|1944|The Mummy's Curse
tt0037099|1944|The Mummy's Ghost
tt0039234|1945|A Cage of Nightingales
tt0037630|1945|Les Dames du Bois de Boulogne
tt0038008|1945|Pursuit to Algiers
tt0038043|1945|The Red Meadows
tt0037426|1945|The Turning Point
tt0038984|1946|A Stolen Life
tt0038760|1946|Men Without Wings
tt0039204|1947|Body and Soul
tt0039725|1947|Possessed
tt0039954|1947|Springtime
tt0039169|1947|The Bachelor and the Bobby-Soxer
tt0039402|1947|The Fugitive
tt0039806|1947|The Sea of Grass
tt0041399|1948|Prison
tt0042029|1949|Encounter at the Elbe
tt0041487|1949|House of Strangers
tt0041555|1949|Knock on Any Door
tt0041428|1949|The Great Gatsby
tt0043019|1950|This Can't Happen Here
tt0043255|1951|Abbott and Costello Meet the Invisible Man
tt0043540|1951|Fixed Bayonets!
tt0043633|1951|Here Comes the Groom
tt0043643|1951|His Kind of Woman
tt0043736|1951|Let's Make It Legal
tt0046889|1955|The Dam Busters
tt0049646|1955|The Quatermass Xperiment
tt0049043|1956|Calle Mayor
tt0050746|1957|The Devil Came at Night
tt0052151|1958|Run Silent, Run Deep
tt0051845|1958|The Last Hurrah
tt0051849|1958|The Left Handed Gun
tt0052700|1959|Compulsion
tt0053002|1959|Les liaisons dangereuses
tt0231477|1959|The Nightingale's Prayer
tt0054425|1960|Taxi for Tobruk
tt0134614|1962|The Girls
tt0054177|1963|Le Petit Soldat
tt0057334|1963|Murder at the Gallop
tt0057532|1963|The Conjugal Bed
tt0057254|1963|The List of Adrian Messenger
tt0059323|1964|Attack and Retreat
tt0058006|1964|Black God, White Devil
tt0056919|1964|Black Peter
"""

private const val blackAndWhite3 = """
tt0058294|1964|Lilith
tt0196530|1965|Empire
tt0060714|1966|Morgan - A Suitable Case for Treatment
tt0061605|1967|The Departure
tt0063803|1967|Who's That Knocking at My Door
tt0064086|1969|Bhuvan Shome
tt0064588|1969|Love Is Colder Than Death
tt0063633|1969|The Cremator
tt0067517|1971|Officers
tt0096251|1989|Tetsuo: The Iron Man
tt0099949|1990|Korczak
tt0102687|1991|Poison
tt0105750|1992|The Bohemian Life
tt1854513|2012|Blancanieves
tt10986222|2021|C'mon C'mon
tt37304295|2026|Fatherland
tt0000465|1903|The Kingdom of the Fairies
tt0201403|1912|1812
tt0002199|1912|From the Manger to the Cross
tt0368309|1913|Twilight of a Woman's Soul
tt0208919|1914|Drama in the Futurists' Cabaret No. 13
tt0003665|1914|The Battle of the Sexes
tt0004635|1914|The Squaw Man
tt0004026|1915|The Golem
tt0006517|1916|Civilization
tt0008150|1916|Joan the Woman
tt0006405|1916|The Battle of the Somme
tt0007522|1916|The Wings
tt0010208|1919|Harakiri
tt0002423|1919|Madame DuBarry
tt0012651|1921|The Haunted Castle
tt0014417|1922|La Roue
tt0013501|1922|Polikushka
tt0016473|1925|The Unholy Three
tt0017162|1926|Moana
tt0016726|1926|The Devil's Wheel
tt0017350|1926|The Scarlet Letter
tt0017293|1926|The Three Million Trial
tt0017809|1927|The Girl with the Hat Box
tt0017979|1927|The Private Life of Helen of Troy
tt0018907|1928|4 Devils
tt0018841|1928|The House on Trubnaya
tt0019574|1928|White Shadows in the South Seas
tt0019843|1929|Dynamite
tt0020232|1929|Fragment of an Empire
tt0020092|1929|The Letter
tt0020543|1929|The Valiant
tt0021576|1930|À propos de Nice
tt0021778|1931|Dance, Fools, Dance
tt0021873|1931|Five Star Final
tt0021636|1931|The Bad Sister
tt0023731|1932|20,000 Years in Sing Sing
tt0022685|1932|A Bill of Divorcement
tt0022689|1932|Bird of Paradise
tt0023634|1932|I Was Born, But...
tt0023194|1932|The Mask of Fu Manchu
tt0022867|1933|Ecstasy
tt0024675|1933|Today We Live
tt0025617|1934|The Painted Veil
tt0026787|1935|No More Ladies
tt0026406|1935|The Ghost Goes West
tt0026912|1935|The Raven
tt0027235|1935|The Youth of Maxim
tt0028436|1936|By the Bluest of Seas
tt0027690|1936|The Gorgeous Hussy
tt0027969|1936|The Milky Way
tt0252612|1936|The Space Voyage
tt0028373|1936|Three Smart Girls
tt0028505|1936|Wife vs. Secretary
tt0028988|1937|Heidi
tt0029682|1937|Topper
tt0029923|1938|Block-Heads
tt0031060|1939|At the Circus
tt0031647|1939|Midnight
tt0031919|1939|Shchors
tt0031835|1939|The Rains Came
tt0031968|1939|The Spy in Black
tt0032676|1940|Knute Rockne, All American
tt0032635|1940|The Invisible Man Returns
tt0033873|1941|Man Hunt
tt0033533|1941|The Devil and Miss Jones
tt0034890|1942|In This Our Life
tt0035521|1942|Les Visiteurs du Soir
tt0035419|1942|Tarzan's New York Adventure
tt0034798|1942|The Glass Key
tt0035583|1942|You Were Never Lovelier
tt0034694|1943|Edge of Darkness
tt0034922|1943|Journey into Fear
tt0036748|1944|Days of Glory
tt0036962|1944|It Happened Tomorrow
tt0037077|1944|The Miracle of Morgan's Creek
tt0037248|1944|The Scarlet Claw
tt0037482|1944|Zoya
tt0167227|1945|Kashchey the Deathless
tt0037885|1945|Love Letters
tt0028445|1946|A Day in the Country
tt0038492|1946|Dragonwyck
tt0039545|1946|Lady in the Lake
tt0154942|1946|Neecha Nagar
tt0039834|1947|A Ship Bound for India
tt0039132|1947|Admiral Nachimow
tt0039152|1947|Angel and the Badman
tt0040622|1947|Music in Darkness
tt0039349|1947|The Egg and I
tt0041088|1948|Act of Violence
tt0040418|1948|Port of Call
tt0040834|1948|State of the Union
tt0040160|1948|The Big Clock
tt0041615|1949|Madame Bovary
tt0041967|1949|Tokyo Joe
tt0042355|1950|Story of a Love Affair
tt0041928|1950|The Stratton Story
tt0041998|1950|Thirst
tt0043299|1951|As Young as You Feel
tt0043792|1951|The Mating Season
tt0045012|1952|Pat and Mike
tt0044419|1952|The Big Sky
tt0045468|1953|Abbott and Costello Go to Mars
tt0045564|1953|The Blue Gardenia
tt0047167|1954|A Lesson in Love
tt0046799|1954|Boot Polish
tt0047892|1956|Bob le flambeur
tt0197521|1956|Godzilla, King of the Monsters!
tt0049207|1956|The Railroad Man
tt0049839|1956|The Roof
tt0050766|1957|Night of the Demon
tt0051588|1958|It Happened in Broad Daylight
tt0052954|1959|Kaagaz Ke Phool
tt0053039|1959|The Facts of Murder
tt0052698|1960|Classe tous risques
tt0054091|1960|Seven Days... Seven Nights
tt0054371|1960|The Thousand Eyes of Dr. Mabuse
tt0055353|1961|A Raisin in the Sun
tt0055796|1962|Billy Budd
tt0216823|1962|Ibu Mertua-ku
tt0055858|1962|La commare secca
tt0056210|1962|Mafioso
tt0056468|1962|The Condemned of Altona
tt0056467|1962|The Seven Deadly Sins
tt0057263|1963|Love with the Proper Stranger
tt0057443|1963|The Girl Who Knew Too Much
tt0057051|1964|Let's Rob the Bank
tt0058382|1964|Murder Ahoy!
tt0058541|1964|Sallah Shabati
tt0057840|1964|The Americanization of Emily
tt0314947|1964|The Lark
tt0057991|1965|Give me a complaints book
tt0059309|1965|In Harm's Way
tt0060094|1965|The Alphabet Murders
tt0179492|1965|Three Rooms in Manhattan
tt0065436|1970|Even Dwarfs Started Small
tt0073107|1975|Hester Street
tt0082138|1981|Carbon Copy
tt0092972|1987|Epidemic
tt6164502|2017|November
tt21800162|2023|There Is Still Tomorrow
tt36243564|2025|The Stranger
tt0225132|1902|Robinson Crusoe
tt0184703|1913|Antony and Cleopatra
tt0005805|1914|A Nest of Noblemen
tt0003618|1914|An American Citizen
tt0005916|1915|After Death
tt0005061|1915|Carmen
tt0006243|1915|The Warrens of Virginia
tt0007755|1917|Bucking Broadway
tt0008536|1917|Satan Triumphant
tt0007761|1917|The Butcher Boy
tt0008443|1917|The Poor Little Rich Girl
tt0008879|1918|The Outlaw and His Wife
tt0009937|1919|Blind Husbands
tt0011500|1920|On the Red Front
tt0011960|1921|The Wild Cat
tt0012938|1922|Beyond the Rocks
tt0013597|1922|Sherlock Holmes
tt0230794|1923|Locksmith and Chancellor
tt0014440|1923|Scaramouche
tt0015508|1923|Woman to Woman
tt0014672|1924|America
tt0015136|1924|Michael
tt0015213|1924|Papirosnitsa ot Mosselproma
tt0015240|1924|The Adventures of Oktyabrina
tt0016104|1925|The Merry Widow
tt0017159|1926|Miss Mend
tt0018290|1926|Prostitute
tt5229214|1926|Tale of the Woods
tt0016938|1926|The Great Gatsby
tt0019558|1926|The Wedding March
tt0017480|1926|Torrent
tt0017748|1927|Man from the Restaurant
tt0017797|1927|The Decembrists
tt0018269|1927|The Poet and the Tsar
tt0018451|1927|The Student Prince in Old Heidelberg
tt0019096|1928|Lights of New York
tt0018770|1928|The Fall of the House of Usher
tt0019195|1928|The Mysterious Lady
tt0020230|1929|The New Babylon
tt0022215|1931|Alone
tt0022150|1931|Le Million
tt0021128|1931|Mary
tt0022453|1931|Susan Lenox
tt0022626|1932|American Madness
tt0024480|1932|July 14
tt0023305|1932|One Way Passage
tt0023385|1932|Red-Headed Woman
tt0023943|1933|The Devil's Brother
tt0024963|1934|Chained
tt0025173|1934|The Girl from Missouri
tt0026095|1935|La Bandera
tt0026685|1935|Mark of the Vampire
tt0026164|1935|The Call of the Wild
tt0026874|1936|Girl Friends
tt0027752|1936|The Only Son
tt0028108|1936|The Plainsman
tt0028355|1936|Theodora Goes Wild
tt0028413|1937|The Thirteen
tt0030442|1938|Merrily We Live
tt0030811|1938|Suez
tt0030044|1938|The Dawn Patrol
tt0030865|1938|Three Comrades
tt0031377|1939|Golden Boy
tt0032636|1939|Invisible Stripes
tt0032339|1940|A Chump at Oxford
tt0032181|1940|Abe Lincoln in Illinois
tt0032825|1940|Musical Story
tt0033105|1940|Strange Cargo
tt0184823|1940|The Foundling
tt0167474|1940|Vasilisa the Beautiful
tt0034147|1941|Salavat Yulayev
tt0034093|1941|Stormy Waters
tt0034236|1941|The Strawberry Blonde
tt0034409|1941|You'll Never Get Rich
tt0034449|1942|All Through the Night
tt0035230|1942|Four Steps in the Clouds
tt0034778|1942|Gentleman Jim
tt0035096|1942|The Mummy's Tomb
tt0035460|1942|Tortilla Flat
tt0036349|1943|Sherlock Holmes in Washington
tt0036430|1943|This Is the Army
tt0036891|1944|Hail the Conquering Hero
tt0034493|1944|The Children Are Watching Us
tt0037168|1944|The Pearl of Death
tt0037691|1945|Fallen Angel
tt0037589|1945|Girl No. 217
tt0038053|1945|Saratoga Trunk
tt0037794|1945|Sherlock Holmes and the House of Fear
tt0038120|1945|The Story of G.I. Joe
tt0038417|1946|Cloak and Dagger
tt0039682|1947|Angelina
tt0039208|1947|Boomerang
tt0038476|1947|Devil in the Flesh
tt0039428|1947|Golden Earrings
tt5115690|1947|La perla
tt0037981|1947|La perla
tt0039822|1947|Le Silence de la mer
tt0173149|1947|Private Aleksandr Matrosov
tt0039737|1947|Pursued
tt0039833|1948|Ballad of Siberia
tt0040257|1948|Cry of the City
tt0040639|1948|Dutch in Seven Lessons
tt0040092|1948|L'Amore
tt0039790|1948|The Russian Question
tt0041161|1949|Barsaat
tt0040221|1949|Caught
tt0041767|1949|Prince of Foxes
tt0041445|1949|The Hasty Heart
tt0042579|1950|House by the River
tt0042792|1950|No Way Out
tt0042894|1950|Right Cross
tt0042210|1951|Atoll K
tt0043759|1951|Love Nest
tt0043350|1951|The Blue Veil
tt0043961|1951|The Red Badge of Courage
tt0046712|1953|Anatahan
tt0046004|1953|Little Fugitive
tt0045557|1953|The Bigamist
tt0045816|1953|The Girl Who Had Everything
tt0046094|1953|The Moon Is Blue
tt0048499|1955|La Pointe Courte
tt0047880|1955|The Big Knife
tt0049001|1956|The Immortal Garrison
tt0049531|1956|The Mystery of Picasso
tt0050347|1957|Edge of the City
tt0249795|1957|Mayabazar
tt0050762|1957|Nine Lives
tt0052270|1958|A Tale of Two Cities
tt0052655|1959|A Bucket of Blood
tt0052631|1959|The Black Orchid
tt0054042|1960|Macario
tt0055597|1961|Victim
tt0055904|1962|Le Diable et les Dix Commandements
tt0052646|1962|The Brain That Wouldn't Die
tt0054665|1962|The Fabulous Baron Munchausen
tt0056417|1962|The Road to Hong Kong
tt0056850|1963|Bandini
tt0056846|1963|Bay of Angels
tt0057652|1963|The Victors
tt0058701|1964|A Married Woman
tt0056371|1964|Before the Revolution
tt0058123|1964|Joy House
tt0058301|1964|Lorna
tt0187513|1964|Sleep
tt0059823|1965|God's Thunder
tt0059297|1965|I Saw What You Did
tt0061589|1967|Dont Look Back
tt1808482|1968|Solaris
tt0063084|1968|The Hour of the Furnaces
tt0063845|1968|The Little Golden Calf
tt0063840|1968|Zigzag of Success
tt0064542|1969|Spring
tt0065417|1970|Days and Nights in the Forest
tt0064553|1970|King Lear
tt0068814|1972|The Goat Horn
tt0109913|1994|Go Fish
tt0249241|2000|Werckmeister Harmonies
tt0475169|2005|13 Tzameti
tt27180099|2024|Grand Tour
"""

/** The films that won the great prizes, newest first. */
object AwardWinners {
    val films: FixedFilms = FixedFilms(listOf(awardWinners0), 24)
}

private const val awardWinners0 = """
tt35410859|2026|Fjord
tt30144839|2025|One Battle After Another
tt14205554|2025|KPop Demon Hunters
tt36491653|2025|It Was Just an Accident
tt14905854|2025|Hamnet
tt31189315|2025|Father Mother Sister Brother
tt28607951|2024|Anora
tt4772188|2024|Flow
tt20215234|2024|Conclave
tt8999762|2024|The Brutalist
tt20221436|2024|Emilia Pérez
tt29439114|2024|The Room Next Door
tt15398776|2023|Oppenheimer
tt8055182|2023|The Boy and the Heron
tt17009710|2023|Anatomy of a Fall
tt14230458|2023|Poor Things
tt6710474|2022|Everything Everywhere All at Once
tt1016150|2022|All Quiet on the Western Front
tt1488589|2022|Guillermo del Toro's Pinocchio
tt7322224|2022|Triangle of Sadness
tt14208870|2022|The Fabelmans
tt11813216|2022|The Banshees of Inisherin
tt21374850|2022|All the Beauty and the Bloodshed
tt10366460|2021|CODA
tt3581652|2021|West Side Story
tt10293406|2021|The Power of the Dog
tt2953050|2021|Encanto
tt10944760|2021|Titane
tt13880104|2021|Happening
tt9770150|2020|Nomadland
tt2948372|2020|Soul
tt13143964|2020|Borat Subsequent Moviefilm: Delivery of Prodigious Bribe to American Regime for Make Benefit Once Glorious Nation of Kazakhstan
tt6751668|2019|Parasite
tt1979376|2019|Toy Story 4
tt8579674|2019|1917
tt7131622|2019|Once Upon a Time in Hollywood
tt7286456|2019|Joker
tt6966692|2018|Green Book
tt6155172|2018|Roma
tt4633694|2018|Spider-Man: Into the Spider-Verse
tt8075192|2018|Shoplifters
tt1727824|2018|Bohemian Rhapsody
tt5580390|2017|The Shape of Water
tt2380307|2017|Coco
tt5027774|2017|Three Billboards Outside Ebbing, Missouri
tt4995790|2017|The Square
tt4925292|2017|Lady Bird
tt4975722|2016|Moonlight
tt3783958|2016|La La Land
tt2948356|2016|Zootopia
tt5168192|2016|I, Daniel Blake
tt5843990|2016|The Woman Who Left
tt1895587|2015|Spotlight
tt1663202|2015|The Revenant
tt2096673|2015|Inside Out
tt4082068|2015|Dheepan
tt3659388|2015|The Martian
tt4721400|2015|From Afar
tt2562232|2014|Birdman or (The Unexpected Virtue of Ignorance)
tt2562232|2014|Birdman
tt2245084|2014|Big Hero 6
tt1065073|2014|Boyhood
tt2758880|2014|Winter Sleep
tt2278388|2014|The Grand Budapest Hotel
tt1883180|2014|A Pigeon Sat on a Branch Reflecting on Existence
tt2024544|2013|12 Years a Slave
tt1454468|2013|Gravity
tt2294629|2013|Frozen
tt2278871|2013|Blue Is the Warmest Colour
tt1800241|2013|American Hustle
tt3172520|2013|Sacro GRA
tt1024648|2012|Argo
tt0454876|2012|Life of Pi
tt1217209|2012|Brave
tt1602620|2012|Amour
tt1707386|2012|Les Misérables
tt2299842|2012|Pietà
tt1655442|2011|The Artist
tt1192628|2011|Rango
tt0478304|2011|The Tree of Life
tt1033575|2011|The Descendants
tt1437357|2011|Faust
tt1504320|2010|The King's Speech
tt0435761|2010|Toy Story 3
tt1285016|2010|The Social Network
tt1588895|2010|Uncle Boonmee Who Can Recall His Past Lives
tt0842926|2010|The Kids Are All Right
tt1421051|2010|Somewhere
tt0887912|2009|The Hurt Locker
tt1049413|2009|Up
tt1149362|2009|The White Ribbon
tt0499549|2009|Avatar
tt1119646|2009|The Hangover
tt1483831|2009|Lebanon
tt1010048|2008|Slumdog Millionaire
tt0910970|2008|WALL-E
tt1068646|2008|The Class
tt0497465|2008|Vicky Cristina Barcelona
tt1125849|2008|The Wrestler
tt0477348|2007|No Country for Old Men
tt0382932|2007|Ratatouille
tt0783233|2007|Atonement
tt1032846|2007|4 Months, 3 Weeks and 2 Days
tt0408236|2007|Sweeney Todd: The Demon Barber of Fleet Street
tt0808357|2007|Lust, Caution
tt0407887|2006|The Departed
tt0366548|2006|Happy Feet
tt0436697|2006|The Queen
tt0475276|2006|United 93
tt0460989|2006|The Wind That Shakes the Barley
tt0449467|2006|Babel
tt0443489|2006|Dreamgirls
tt0859765|2006|Still Life
tt0375679|2005|Crash
tt0388795|2005|Brokeback Mountain
tt0312004|2005|Wallace & Gromit: The Curse of the Were-Rabbit
tt0456396|2005|L'Enfant
tt0358273|2005|Walk the Line
tt0405159|2004|Million Dollar Baby
tt0317705|2004|The Incredibles
tt0338751|2004|The Aviator
tt0383694|2004|Vera Drake
tt0361596|2004|Fahrenheit 9/11
tt0375063|2004|Sideways
tt0167260|2003|The Lord of the Rings: The Return of the King
tt0266543|2003|Finding Nemo
tt0311113|2003|Master and Commander: The Far Side of the World
tt0363589|2003|Elephant
tt0335266|2003|Lost in Translation
tt0376968|2003|The Return
tt0299658|2002|Chicago
tt0253474|2002|The Pianist
tt0245429|2002|Spirited Away
tt0274558|2002|The Hours
tt0318411|2002|The Magdalene Sisters
tt0268978|2001|A Beautiful Mind
tt0126029|2001|Shrek
tt0120737|2001|The Lord of the Rings: The Fellowship of the Ring
tt0208990|2001|The Son's Room
tt0203009|2001|Moulin Rouge!
tt0265343|2001|Monsoon Wedding
tt0172495|2000|Gladiator
tt0181865|2000|Traffic
tt0190332|2000|Crouching Tiger, Hidden Dragon
tt0168629|2000|Dancer in the Dark
tt0181875|2000|Almost Famous
tt0255094|2000|The Circle
tt0169547|1999|American Beauty
tt0185125|1999|All About My Mother
tt0200071|1999|Rosetta
"""
