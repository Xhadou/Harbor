# Every service Harbor asks, made up, in memory: python fake.py [port]. The app sends everything here with the host it meant in X-Host.
import json,re,secrets,time,datetime as D,random,zlib,sys,threading,os
from urllib.parse import parse_qs,unquote,urlparse
from http.server import ThreadingHTTPServer,BaseHTTPRequestHandler
import art
PORT=int(sys.argv[1]) if len(sys.argv)>1 else 9107
KEEP=os.path.join(os.path.dirname(os.path.abspath(__file__)),'state.json')
TODAY=D.date.today(); day=lambda n:(TODAY+D.timedelta(n)).isoformat()
mode={'down':set(),'slow':0}
# ---- titles
FILMS="The Glass Harbour|Night Ferry|Salt and Cinder|A Quiet Orbit|Paper Lanterns|The Long Tide|Northbound|Amber Street|Winter Signal|Low Water|The Cartographer|Second Moon|Harvest of Static|The Tin Astronaut|Blue Hour Motel|Every Other Sunday|The Last Lamplighter|Copper Canyon|Swimming to Oslo|A Fox in the Orchard|Kingdom of Rust|The Weather Thief|Small Hours|Under the Marigolds|The Bone Clock Affair|Halfway to Mars|Mother of Storms|The Understudy|Ghost Train to Lisbon|What the River Kept|Velvet Static|The Honest Forger|Nine Bells|Dust and Honey|The Snow Accountant|Tomorrow's Radio|Lighthouse for Sale|The Sparrow Job|A Map of Nowhere|Iron Garden|The Extraordinarily Long and Winding Journey of Mister Pemberton Through the Seven Valleys".split('|')
SHOWS="Harbour Lights|The Night Shift Diaries|Saltmarsh|Signal Lost|The Orchard Club|Paper Kingdom|Cold Meridian|Fathom|The Quiet Ones|Station Eleven Miles|Marrow Creek|The Cartwright File|Low Orbit|Tidewater|Little Hours|Black Kettle|The Velvet Room|Foxglove|North of Everything|Amberline|The Clockmakers|Undertow|Second Winter|Gilded|The Far Field|Hollow Pines|Ordinary Magic|Borrowed Time|The Ferrymen|Greenhouse".split('|')
ANIME=[("Starfall Courier","Hoshifuri no Haitatsunin","星降る配達人"),("Moonlit Teahouse","Tsukiyo no Chaya","月夜の茶屋"),("Iron Petals","Tetsu no Hanabira","鉄の花びら"),("Skyward Academy","Soramuki Gakuen","空向き学園"),("The Lantern Witch","Akari no Majo","灯りの魔女"),("Railway to the Clouds","Kumo e no Tetsudou","雲への鉄道"),("Blade of the Quiet Sea","Nagi no Yaiba","凪の刃"),("My Neighbour Is a Comet","Tonari no Suisei","隣の彗星"),("Snowfield Detectives","Yukihara Tanteidan","雪原探偵団"),("Paper Dragon","Kami no Ryuu","紙の竜"),("Summer Without Rain","Ame no Nai Natsu","雨のない夏"),("Clockwork Shrine","Karakuri Jinja","絡繰神社"),("Volt Runner","Boruto Rannaa","ボルトランナー"),("The Ninth Garden","Kokonotsume no Niwa","九つ目の庭"),("Harbour Spirits","Minato no Tamashii","港の魂"),("Glass Knight","Garasu no Kishi","硝子の騎士")]
A="Crimson Silver Hidden Broken Golden Silent Wandering Electric Frozen Distant Burning Forgotten Secret Endless Gentle Restless Wooden Painted Hollow Shining Scarlet Midnight Emerald Paper Stolen Sleeping Northern Drifting".split()
N="Harbour Orchard Lantern Meridian Garden Railway Compass Island Letter Kingdom Theatre Winter River Carousel Observatory Bridge Library Station Valley Signal Voyage Atlas Bakery Summit Parade Archive Tide Forest".split()
r0=random.Random(11)
def more(names,n,seed):
    r=random.Random(seed); out=list(names); seen=set(out)
    while len(out)<n:
        a,b,c=r.choice(A),r.choice(N),r.choice(N); s=r.choice([f"The {a} {b}",f"{a} {b}",f"{b} of the {c}",f"A {a} {b}",f"{b} & {c}"])
        if s not in seen and b!=c: seen.add(s); out.append(s)
    return out
FILMS=more(FILMS,360,1); SHOWS=more(SHOWS,240,2)
PLOTS=["A lighthouse keeper finds a letter addressed to somebody who will not be born for another hundred years, and sets out to deliver it before the light goes out for good.","When the last ferry of the night never arrives, five strangers on the quay discover that each of them was waiting for the same passenger.","A retired forger is hired to copy a painting that nobody has ever seen, and slowly begins to remember painting it.","Two sisters reopen their grandmother's cinema in a town that has forgotten what films are for.","An accountant snowed in at a mountain station finds that the books have been balanced by someone who died in 1911.","Radio operators on opposite sides of a frozen sea fall into a conversation that neither government wants to end."]
G={28:"Action",12:"Adventure",16:"Animation",35:"Comedy",80:"Crime",99:"Documentary",18:"Drama",10751:"Family",14:"Fantasy",36:"History",27:"Horror",10402:"Music",9648:"Mystery",10749:"Romance",878:"Science Fiction",53:"Thriller",10752:"War",37:"Western",10759:"Action & Adventure",10762:"Kids",10765:"Sci-Fi & Fantasy",10768:"War & Politics",10764:"Reality",10766:"Soap",10767:"Talk",10763:"News"}
MG=[18,28,12,35,80,14,27,9648,10749,878,53,10751,36,99,16,10402,10752,37]; TG=[18,10759,35,80,9648,10765,10751,16,99,10762,10768,37]
LANG=["en","en","en","en","en","en","fr","es","ko","ja","de","hi","it","sv"]; LAND=dict(en="US",fr="FR",es="ES",ko="KR",ja="JP",de="DE",hi="IN",it="IT",sv="SE"); LNAME=dict(en="English",fr="French",es="Spanish",ko="Korean",ja="Japanese",de="German",hi="Hindi",it="Italian",sv="Swedish")
H=lambda *a:zlib.crc32(repr(a).encode())
def film(i):  # 1..360
    r=random.Random(i*31); lang='en' if i<=41 else r.choice(LANG); g=r.sample(MG,r.choice([2,2,3])); 
    if lang=='ja' and 16 in g: g.remove(16)
    d=day(-r.randint(3,60)) if i%9==0 else day(r.randint(5,200)) if i%23==0 else f"{r.randint(1972,2026)}-{r.randint(1,11):02d}-{r.randint(1,28):02d}"
    if i==1: d="2024-10-11"; g=[18,9648,12]
    return dict(k='movie',i=i,name=FILMS[i-1],lang=lang,g=g,date=d,vote=round(r.uniform(5.6,8.8),1),votes=r.randint(300,24000),pop=round(r.uniform(5,400),1),plot=PLOTS[i%6],cert=r.choice(["PG-13","PG","R","PG-13","G"]) if 10751 not in g else r.choice(["G","PG"]),saga=(3000+(i-1)//4) if i<=48 and i%4 in(1,2,3) else None)
def show(i):  # 1001..1240, anime 2001..2016
    n=i-1000; r=random.Random(i*17)
    if i>2000:
        a=ANIME[i-2001]; return dict(k='tv',i=i,name=a[0],orig=a[2],lang='ja',g=[16,10759,10765],date=f"{r.randint(2009,2025)}-04-0{r.randint(1,9)}",vote=round(r.uniform(7,9),1),votes=r.randint(900,9000),pop=round(r.uniform(50,300),1),plot=PLOTS[i%6],cert="TV-14",ns=[(1,70)] if i==2001 else [(1,12),(2,12)])
    lang='en' if n<=30 else r.choice(LANG); g=r.sample(TG,2)
    if lang=='ja' and 16 in g: g.remove(16)
    ns=[(s,r.choice([6,8,10])) for s in range(1,r.choice([2,3,4,5]))]
    if n==1: ns=[(0,2),(1,8),(2,8),(3,8)]; g=[18,9648]
    return dict(k='tv',i=i,name=SHOWS[n-1],lang=lang,g=g,date=f"{r.randint(1994,2025)}-0{r.randint(1,9)}-1{r.randint(0,9)}",vote=round(r.uniform(5.9,9.1),1),votes=r.randint(200,16000),pop=round(r.uniform(5,400),1),plot=PLOTS[(i+2)%6],cert=r.choice(["TV-14","TV-MA","TV-PG"]) if not {10762,10751}&set(g) else r.choice(["TV-Y","TV-G","TV-Y7"]),ns=ns)
MOVIES={i:film(i) for i in range(1,361)}; TV={i:show(i) for i in list(range(1001,1241))+list(range(2001,2017))}
ALL={**MOVIES,**TV}
tt=lambda t:f"tt{90000000+t['i']}"
def by_tt(x):
    n=int(re.sub(r'\D','',x.split(':')[0]) or 0)-90000000
    return ALL.get(n)
FN="Ada Mina Theo Iris Jonas Lena Rafael Nora Silas Vera Hugo Clara Owen Maeve Tomas Ines Felix Edith Kofi Amara Yuki Dara Otto Selma".split(); LN="Lindqvist Okafor Marlowe Castellan Winters Haruno Delacroix Bright Vasquez Thorne Eklund Moreau Sato Penrose Adeyemi Quill Rosen Hale Ferreira Lowe".split()
PEOPLE={i:f"{FN[(i*7)%24]} {LN[(i*11)%20]}" for i in range(1,121)}
CH="Captain Elspeth Rowe|Tobias|The Keeper|Marguerite Vale|Inspector Doyle|Young Anna|Dr. Halloran|The Stranger|Pip|Mrs. Abernathy|Luca|Sergeant Finch".split('|')
def cast(t):
    r=random.Random(t['i']*5); return r.sample(range(1,121),14)
def brief(t,lang='en'):
    b=dict(id=t['i'],overview=t['plot'],poster_path=f"/p{t['i']}.jpg",backdrop_path=f"/b{t['i']}.jpg",genre_ids=t['g'],original_language=t['lang'],vote_average=t['vote'],vote_count=t['votes'],popularity=t['pop'],adult=False,origin_country=[LAND[t['lang']]],media_type=t['k'])
    if t['k']=='movie': b.update(title=t['name'],original_title=t['name'],release_date=t['date'],video=False)
    else: b.update(name=t['name'],original_name=t.get('orig',t['name']),first_air_date=t['date'])
    return b
def episodes(t,s):
    n=dict(t['ns'])[s]; last=t['ns'][-1][0]; out=[]
    for e in range(1,n+1):
        if s==last and t['i']%3==1 and t['i']<2000 or t['i'] in(2002,2003,2004) and s==last: d=day(-7*(n-e)+7*(2+t['i']%3))
        else: y=D.date.fromisoformat(t['date'])+D.timedelta(365*max(0,s-1)+7*e); d=min(y,TODAY-D.timedelta(30)).isoformat()
        nm=["The Letter","Low Tide","What the Fog Said","A Light in Room Nine","The Second Keeper","Undertow","Everything We Buried at Sea and Why It Would Not Stay There","Home Water","The Ferry","Northern Line","Still Air","Last Call"][(e-1+s)%12]
        out.append(dict(id=t['i']*1000+s*100+e,season_number=s,episode_number=e,name=nm,overview=PLOTS[(e+s)%6],still_path=f"/s{t['i']}x{s}x{e}.jpg",air_date=d,runtime=44+e%9,vote_average=round(7+((e*3+s)%17)/10,1),vote_count=420,crew=[],guest_stars=[]))
    return out
def seasons(t): return [dict(id=t['i']*10+s,season_number=s,name="Specials" if s==0 else (f"Season {s}" if t['i']!=1001 or s!=3 else "The Homecoming"),episode_count=n,overview=PLOTS[s%6],poster_path=f"/p{t['i']+s*7000}.jpg",air_date=(episodes(t,s)[0]['air_date']),vote_average=7.9) for s,n in t['ns']]
VID=[dict(id=f"v{i}",site="YouTube",key=f"madeUp{i:05d}",name=n,type=k,official=True,published_at=f"2024-0{i+1}-01T00:00:00Z",iso_639_1="en",size=1080) for i,(n,k) in enumerate([("Official Trailer","Trailer"),("Teaser","Teaser"),("The Lighthouse Set","Featurette"),("Opening Scene","Clip")])]
SERV=[(8,"Netflix"),(9,"Amazon Prime Video"),(337,"Disney Plus"),(350,"Apple TV+"),(1899,"HBO Max"),(15,"Hulu"),(531,"Paramount Plus"),(386,"Peacock Premium")]
def saga(s):
    parts=[t for t in MOVIES.values() if t['saga']==s] or [MOVIES[1+s%300],MOVIES[2+s%300],MOVIES[3+s%300]]
    return dict(id=s,name=f"{parts[0]['name']} Collection",overview="Three films about people who wait by the water. "+parts[0]['plot'],poster_path=f"/p{parts[0]['i']}.jpg",backdrop_path=f"/b{parts[0]['i']}.jpg",parts=[brief(p) for p in parts])
def person(i): return dict(id=i,name=PEOPLE[i],profile_path=f"/f{i}.jpg",known_for_department="Acting" if i%6 else "Directing",popularity=round(100-i/3,1),gender=1+i%2,adult=False,known_for=[brief(t) for t in works(i)[:3]])
def works(i): return [t for t in ALL.values() if i in cast(t)] or list(MOVIES.values())[:6]
def credits(i,only=None):
    c=[{**brief(t),'character':CH[(i+n)%12],'order':cast(t).index(i) if i in cast(t) else 9,'credit_id':f"c{n}",'episode_count':14} for n,t in enumerate(works(i)) if only in(None,t['k'])]
    w=[{**brief(t),'job':'Director' if n%2 else 'Writer','department':'Directing' if n%2 else 'Writing','credit_id':f"w{n}"} for n,t in enumerate(works((i*3)%120+1)[:7]) if only in(None,t['k'])]
    return dict(cast=c,crew=w,id=i)
def whole(t,more):
    b=brief(t); b.pop('media_type'); r=random.Random(t['i']); c=cast(t); kin=[x for x in ALL.values() if x['k']==t['k'] and set(x['g'])&set(t['g']) and x['i']!=t['i']]; r.shuffle(kin)
    b.update(genres=[dict(id=g,name=G[g]) for g in t['g']],status="Released" if t['k']=='movie' else "Returning Series",tagline="Some letters take the long way.",imdb_id=tt(t),homepage="",production_companies=[dict(id=41+t['i']%5,name=["Tern & Tide Pictures","Low Lamp Films","Northlight","Paper Boat","Halyard Studios"][t['i']%5],logo_path=None,origin_country="US")],production_countries=[dict(iso_3166_1=LAND[t['lang']],name={"US":"United States of America","JP":"Japan"}.get(LAND[t['lang']],LAND[t['lang']]))],spoken_languages=[dict(iso_639_1=t['lang'],english_name=LNAME[t['lang']],name=LNAME[t['lang']])])
    if t['k']=='movie': b.update(runtime=112,budget=38_000_000,revenue=214_000_000,belongs_to_collection={k:saga(t['saga'])[k] for k in('id','name','poster_path','backdrop_path')} if t['saga'] else None)
    else:
        S=seasons(t); eps=[e for s,_ in t['ns'] if s for e in episodes(t,s)]; nxt=next((e for e in eps if e['air_date']>TODAY.isoformat()),None); last=[e for e in eps if e['air_date']<=TODAY.isoformat()]
        b.update(seasons=S,number_of_seasons=sum(1 for s in S if s['season_number']),number_of_episodes=len(eps),episode_run_time=[48],last_air_date=last[-1]['air_date'] if last else None,next_episode_to_air=nxt,last_episode_to_air=last[-1] if last else None,networks=[dict(id=213+t['i']%4,name=["Meridian","Channel Nine","Northwave","Lantern"][t['i']%4],logo_path=f"/m{t['i']%4}.png",origin_country="US")],created_by=[dict(id=c[0],name=PEOPLE[c[0]],profile_path=f"/f{c[0]}.jpg")],in_production=bool(nxt),type="Scripted")
    C=[dict(id=p,name=PEOPLE[p],character=CH[n%12],profile_path=f"/f{p}.jpg" if n!=5 else None,order=n,known_for_department="Acting") for n,p in enumerate(c[:12])]
    crew=[dict(id=c[12],name=PEOPLE[c[12]],job="Director",department="Directing",profile_path=f"/f{c[12]}.jpg"),dict(id=c[13],name=PEOPLE[c[13]],job="Screenplay",department="Writing",profile_path=None),dict(id=c[1],name=PEOPLE[c[1]],job="Producer",department="Production",profile_path=None),dict(id=c[2],name=PEOPLE[c[2]],job="Original Music Composer",department="Sound",profile_path=None)]
    img=images(t)
    parts={'credits':dict(cast=C,crew=crew),'aggregate_credits':dict(cast=[{**x,'roles':[dict(character=x['character'],episode_count=20-x['order'])],'total_episode_count':20-x['order']} for x in C],crew=[{**x,'jobs':[dict(job=x['job'],episode_count=8)]} for x in crew]),
      'recommendations':dict(page=1,results=[brief(x) for x in kin[:14]],total_pages=1),'similar':dict(page=1,results=[brief(x) for x in kin[14:26]],total_pages=1),'videos':dict(results=VID),'images':img,'external_ids':dict(imdb_id=tt(t),tvdb_id=700000+t['i'],wikidata_id=None),
      'release_dates':dict(results=[dict(iso_3166_1="US",release_dates=[dict(certification=t['cert'],type=3,release_date=t['date']+"T00:00:00.000Z"),dict(certification=t['cert'],type=4,release_date=t['date']+"T00:00:00.000Z")])]),'content_ratings':dict(results=[dict(iso_3166_1="US",rating=t['cert'])]),
      'keywords':dict(keywords=[dict(id=1,name="lighthouse"),dict(id=2,name="letters")],results=[dict(id=1,name="lighthouse"),dict(id=2,name="letters")]),'watch/providers':dict(results=dict(US=dict(link="https://example.org/watch",flatrate=[dict(provider_id=p,provider_name=n,logo_path=f"/w{p}.png",display_priority=q) for q,(p,n) in enumerate(SERV) if (t['i']+q)%3==0]))),'reviews':dict(results=[],total_results=0),'alternative_titles':dict(titles=[],results=[]),'translations':dict(translations=[]),'episode_groups':dict(results=[])}
    for m in more: 
        if m in parts: b[m]=parts[m]
        elif m.startswith('season/'): b[m]=season(t,int(m[7:]))
    return b,parts
def images(t):
    one=lambda f,w,h,l,v:dict(file_path=f,width=w,height=h,iso_639_1=l,vote_average=v,vote_count=5,aspect_ratio=w/h)
    return dict(id=t['i'],backdrops=[one(f"/b{t['i']+n*9000}.jpg",1920,1080,None,6-n) for n in range(4)],posters=[one(f"/p{t['i']}.jpg",1000,1500,"en",6),one(f"/t{t['i']}.jpg",1000,1500,None,5)],logos=[one(f"/l{t['i']}.png",800,300,"en",6)])
def season(t,s):
    if s not in dict(t['ns']): return None
    return dict(id=t['i']*10+s,season_number=s,name=f"Season {s}",overview=PLOTS[s%6],poster_path=f"/p{t['i']+s*7000}.jpg",air_date=episodes(t,s)[0]['air_date'],episodes=episodes(t,s))
def listing(L,q,salt,per=20):
    p=int(q.get('page','1')); s=q.get('sort_by','')
    def ok(t):
        g=q.get('with_genres')
        if g and not (any(int(x) in t['g'] for x in re.split(r'[|]',g) if x.isdigit()) if '|' in g else all(int(x) in t['g'] for x in g.split(',') if x.isdigit())): return False
        w=q.get('without_genres')
        if w and any(int(x) in t['g'] for x in re.split('[|,]',w) if x.isdigit()): return False
        l=q.get('with_original_language')
        if l and t['lang'] not in l.split('|'): return False
        o=q.get('with_origin_country')
        if o and LAND[t['lang']] not in re.split('[|,]',o): return False
        for f in('primary_release_date','release_date','first_air_date','air_date'):
            if q.get(f+'.gte') and t['date']<q[f+'.gte'][:10]: return False
            if q.get(f+'.lte') and t['date']>q[f+'.lte'][:10]: return False
        for f in('primary_release_year','first_air_date_year','year'):
            if q.get(f) and t['date'][:4]!=q[f]: return False
        if q.get('vote_average.gte') and t['vote']<float(q['vote_average.gte']): return False
        for f in('with_watch_providers','with_networks','with_companies','with_keywords'):
            if q.get(f) and H(f,q[f],t['i'])%3: return False
        if q.get('with_people') and not any(int(x) in cast(t) for x in re.split('[|,]',q['with_people'])): return False
        c=q.get('certification.lte')
        if c and t['cert'] not in("G","PG","TV-Y","TV-G"): return False
        return True
    L=[t for t in L if ok(t)]
    if s.startswith('vote_average'): L.sort(key=lambda t:-t['vote'])
    elif 'date' in s: L.sort(key=lambda t:t['date'],reverse=s.endswith('desc'))
    else: L.sort(key=lambda t:H(salt,t['i']))
    return dict(page=p,results=[brief(t) for t in L[(p-1)*per:p*per]],total_pages=max(1,-(-len(L)//per)),total_results=len(L))
def match(q,L,key): q=q.lower().strip(); return sorted([x for x in L if q in key(x).lower()],key=lambda x:(not key(x).lower().startswith(q),len(key(x))))
def tmdb(p,q):
    more=[x for x in q.get('append_to_response','').split(',') if x]; a=p.strip('/').split('/')
    salt=json.dumps({k:v for k,v in sorted(q.items()) if k not in('page','api_key','language')})+p
    old=lambda L:[t for t in L if t['date']<=day(0)]; M,T=list(MOVIES.values()),[t for t in TV.values() if t['i']<2000 or H(salt,t['i'])%5==0]
    if a[0]=='find':
        t=by_tt(a[1]); 
        if t is None: t=(M if H(a[1])%2 else T)[H(a[1])%200]; return dict(movie_results=[brief(M[H(a[1])%200])],tv_results=[brief(T[H(a[1])%200])],person_results=[])
        return dict(movie_results=[brief(t)] if t['k']=='movie' else [],tv_results=[brief(t)] if t['k']=='tv' else [],person_results=[])
    if a[0]=='discover': return listing(M if a[1]=='movie' else (list(TV.values()) if q.get('with_original_language')=='ja' or q.get('with_keywords') else T),q,salt)
    if a[0]=='trending':
        if a[1]=='person': return dict(page=1,results=[person(i) for i in range(1,21)],total_pages=1)
        if a[1]=='all': return listing(old(M+T),q,'all')
        x=listing(old(M if a[1]=='movie' else T),q,'trend')
        if q.get('page','1')=='1': x['results']=[brief(ALL[i]) for i in ([1,2,3,4,5,6] if a[1]=='movie' else [1001,1002,1003,1004,1005])]+[y for y in x['results'] if y['id'] not in(1,2,3,4,5,6,1001,1002,1003,1004,1005)][:14]
        return x
    if a[0]=='search':
        Q=q.get('query',''); w=[]
        if a[1] in('movie','multi'): w+=[brief(t) for t in match(Q,M,lambda t:t['name'])]
        if a[1] in('tv','multi'): w+=[brief(t) for t in match(Q,TV.values(),lambda t:t['name'])]
        if a[1] in('person','multi'): w+=[{**person(i),'media_type':'person'} for i in match(Q,PEOPLE,lambda i:PEOPLE[i])]
        if a[1]=='collection':
            S=[saga(3000+n) for n in range(12)]; w=[{k:s[k] for k in('id','name','overview','poster_path','backdrop_path')} for s in S if Q.lower() in s['name'].lower()] 
        if a[1]=='keyword': w=[dict(id=1+H(Q)%900,name=Q)]
        if a[1]=='company': w=[dict(id=41+n,name=x,logo_path=f"/m{n}.png",origin_country="US") for n,x in enumerate(["Tern & Tide Pictures","Low Lamp Films","Northlight"]) if Q.lower() in x.lower()]
        pg=int(q.get('page','1')); return dict(page=pg,results=w[(pg-1)*20:pg*20],total_pages=max(1,-(-len(w)//20)),total_results=len(w))
    if a[0]=='person':
        if a[1]=='popular': pg=int(q.get('page','1')); return dict(page=pg,results=[person(i) for i in range(1+(pg-1)*20,min(121,1+pg*20))],total_pages=6)
        i=int(a[1]); 
        if i not in PEOPLE: i=1+i%120
        if len(a)>2: return credits(i,{'movie_credits':'movie','tv_credits':'tv'}.get(a[2])) if 'credits' in a[2] else dict(id=i,imdb_id=f"nm{9000000+i}",profiles=[])
        b=person(i); b.update(birthday="1978-03-14",deathday=None,place_of_birth="Tromsø, Norway",imdb_id=f"nm{9000000+i}",biography=f"{PEOPLE[i]} grew up beside a harbour and came to acting by accident, after answering an advertisement for a lighthouse guide.\n\nSince then there have been films, long-running shows and two seasons in the theatre. "+PLOTS[0]+" "+PLOTS[2],also_known_as=[],homepage=None)
        if 'combined_credits' in more: b['combined_credits']=credits(i)
        if 'external_ids' in more: b['external_ids']=dict(imdb_id=f"nm{9000000+i}",instagram_id=None)
        if 'images' in more: b['images']=dict(profiles=[dict(file_path=f"/f{i}.jpg",width=600,height=900)])
        return b
    if a[0]=='collection': s=saga(int(a[1])); s['images']=dict(backdrops=[dict(file_path=s['backdrop_path'],width=1920,height=1080,iso_639_1=None,vote_average=5)],posters=[]); return s
    if a[0]=='network': return dict(id=int(a[1]),name="Meridian",logo_path="/m0.png",logos=[dict(file_path="/m0.png",vote_average=5,width=500,height=200)])
    if a[0]=='genre': return dict(genres=[dict(id=g,name=G[g]) for g in (MG if a[1]=='movie' else TG)])
    if a[0]=='configuration' or a[0]=='authentication': return dict(success=True,images=dict(secure_base_url="https://image.tmdb.org/t/p/"))
    if a[0]=='watch': return dict(results=[dict(provider_id=p,provider_name=n,logo_path=f"/w{p}.png",display_priority=k) for k,(p,n) in enumerate(SERV)])
    if a[0] in('movie','tv') and len(a)>1:
        L=M if a[0]=='movie' else T
        if not a[1].isdigit():
            if a[1]=='episode_group': return dict(id=a[2],groups=[dict(id=f"g{n}",name=x,order=n,episodes=[{**e,'order':k} for k,e in enumerate(episodes(TV[2001],1)[n*18:n*18+18])]) for n,x in enumerate(["The First Delivery","Letters from Orbit","The Falling City","Home Again"])])
            if a[1]=='upcoming': L=[t for t in M if t['date']>day(-20)]
            elif a[1]=='top_rated': q={**q,'sort_by':'vote_average.desc'}
            else: L=old(L)
            return listing(L,{k:v for k,v in q.items() if k in('page','sort_by')},p)
        t=ALL.get(int(a[1]))
        if not t or t['k']!=a[0]: return None
        if len(a)==2: return whole(t,more)[0]
        if a[2]=='season':
            s=season(t,int(a[3])); 
            if not s: return None
            if len(a)==4: return s
            if a[4]=='translations': return dict(translations=[dict(iso_639_1='en',iso_3166_1='US',data=dict(name='',overview=PLOTS[int(a[3])%6]))])
            e=next((e for e in s['episodes'] if str(e['episode_number'])==a[5]),None)
            if e and len(a)==6: e=dict(e,credits=dict(cast=whole(t,['credits'])[0]['credits']['cast'][:8],crew=[],guest_stars=[dict(id=99,name=PEOPLE[99],character="The Postman",profile_path="/f99.jpg",order=20)]),images=dict(stills=[dict(file_path=f"/s{t['i']}x{a[3]}x{int(a[5])+n*50}.jpg",width=1280,height=720) for n in range(5)]),external_ids=dict(imdb_id=f"tt{95000000+e['id']%900000}"))
            return e
        if a[2]=='episode_groups': return dict(results=[dict(id="arc1",name="Story Arcs",type=5,group_count=4,episode_count=70)] if t['i']==2001 else [])
        k='/'.join(a[2:]); x=whole(t,[])[1].get(k)
        if k in('recommendations','similar') and q.get('page','1')!='1': x=dict(page=2,results=[],total_pages=1)
        return x if x is not None else dict(results=[])
    return None
# ---- Cinemeta and addons
def meta(t,full=False,id=None):
    m=dict(id=id or tt(t),imdb_id=tt(t),type='movie' if t['k']=='movie' else 'series',name=t['name'],poster=f"https://images.metahub.space/poster/small/{tt(t)}/img",background=f"https://images.metahub.space/background/medium/{tt(t)}/img",logo=f"https://images.metahub.space/logo/medium/{tt(t)}/img",releaseInfo=t['date'][:4]+("" if t['k']=='movie' else "–"),imdbRating=str(t['vote']),genres=[G[g] for g in t['g']],description=t['plot'],released=t['date']+"T00:00:00.000Z",runtime="112 min")
    if full:
        m.update(cast=[PEOPLE[p] for p in cast(t)[:4]],director=[PEOPLE[cast(t)[12]]],trailers=[dict(source="madeUp00000",type="Trailer")],trailerStreams=[dict(ytId="madeUp00000",title=t['name'])])
        if t['k']=='tv': m['videos']=[dict(id=f"{m['id']}:{s}:{e['episode_number']}" if not str(m['id']).startswith('kitsu') else f"{m['id']}:{e['episode_number']}",season=s,episode=e['episode_number'],number=e['episode_number'],name=e['name'],title=e['name'],released=e['air_date']+"T00:00:00.000Z",firstAired=e['air_date']+"T00:00:00.000Z",overview=e['overview'],thumbnail=f"https://image.tmdb.org/t/p/w500{e['still_path']}",rating=str(e['vote_average'])) for s,_ in t['ns'] for e in episodes(t,s)]
    return m
CINE=dict(id="com.linvo.cinemeta",name="Cinemeta",version="3.0.14",description="The official addon for movie and series catalogs",logo="https://image.tmdb.org/t/p/w185/m1.png",resources=["catalog","meta","addon_catalog"],types=["movie","series"],idPrefixes=["tt"],catalogs=[dict(type=k,id="top",name="Popular",extra=[dict(name="genre",options=["Drama","Comedy"]),dict(name="search"),dict(name="skip")]) for k in("movie","series")])
HL=dict(id="org.madeup.harbourlist",name="Harbour Lists",version="1.2.0",description="Hand-made lists of films about water, weather and waiting.",logo="https://image.tmdb.org/t/p/w185/m2.png",resources=["catalog"],types=["movie","series"],catalogs=[dict(type="movie",id="water",name="Films by the Water"),dict(type="series",id="fog",name="Fog and Mystery"),dict(type="movie",id="noir",name="Neon Noir"),dict(type="movie",id="slow",name="Slow Sundays",extra=[dict(name="genre",options=["Drama","Romance"])])],behaviorHints=dict(configurable=True))
LS=dict(id="org.madeup.lanternstreams",name="Lantern Streams",version="0.9.3",description="Sources for the made-up catalogue.",logo="https://image.tmdb.org/t/p/w185/m3.png",resources=[dict(name="stream",types=["movie","series"],idPrefixes=["tt","kitsu"])],types=["movie","series"],catalogs=[])
OS=dict(id="org.madeup.words",name="Tide Subtitles",version="2.0.1",description="Subtitles in many languages.",resources=["subtitles"],types=["movie","series"],idPrefixes=["tt"],catalogs=[])
ADD=dict(harbourlist=HL,lanternstreams=LS,words=OS); HOSTS={"harbourlist.example.org":HL,"lantern.example.org":LS,"words.example.org":OS}
desc=lambda m,u,f=None:dict(transportUrl=u,transportName="",manifest=m,flags=f or {})
addons=[desc(CINE,"https://v3-cinemeta.strem.io/manifest.json",dict(official=True,protected=True))]+[desc(m,f"https://{h}/manifest.json") for h,m in HOSTS.items()]
# The community's directory: a dozen made-up addons, two pages of the ordinary kind.
DIRN=["Anchor Lists","Breakwater Streams","Cartographer","Driftwood Catalogue","Evening Subtitles","Foghorn","Gullwing Anime","High Tide Awards","Ink and Paper","Jetty Kids","Keel","Low Water Classics","Moorings with a name much longer than any row has room for"]
CATS=[("Catalogs","catalogs"),("Streams","streams"),("Subtitles","subtitles"),("Anime","anime")]
DIRA=[]
for i,n in enumerate(DIRN):
    k=n.split()[0].lower(); h=f"{k}.example.org"; c=CATS[2] if 'Subt' in n else CATS[1] if 'Streams' in n else CATS[3] if 'Anime' in n else CATS[0]
    m=dict(id=f"org.madeup.{k}",name=n,version=f"1.{i}.0",description=["Lists kept by hand, a new one every week.","Finds what others leave out, quickly and without noise.","Nothing but old films, told in the order they were made."][i%3],logo=f"https://image.tmdb.org/t/p/w185/m{i+4}.png",resources=["catalog"] if c[1]!='subtitles' else ["subtitles"],types=["movie","series"],catalogs=[],idPrefixes=["tt"],behaviorHints=dict(configurable=i%4==0,configurationRequired=i==5))
    HOSTS[h]=m
    DIRA.append(dict(uuid=f"made-{i}",slug=k,manifestUrl=f"https://{h}/manifest.json",manifest=m,stars=940-61*i,recentStars=12-i if i<10 else 0,categories=[dict(name=c[0],slug=c[1])],createdAt="2026-12-24T10:00:00Z" if i%5==1 else "2025-03-02T10:00:00Z",documentation=f"https://{h}/readme"))
def directory(p,q):
    if p.endswith('/categories'): return dict(categories=[dict(name=a,slug=b) for a,b in CATS])
    for a in DIRA:
        if p.endswith('/addons/'+a['slug']): return a
    if p.endswith('/addons'):
        L=[a for a in DIRA if not q.get('category') or a['categories'][0]['slug']==q['category']]
        if q.get('search'): L=[a for a in L if q['search'].lower() in a['manifest']['name'].lower()]
        return dict(addons=L if q.get('page','1')=='1' else [],pagination=dict(page=1,pages=1,total=len(L)))
def addon(m,p):
    a=unquote(p).strip('/').split('/')
    if a[0]=='manifest.json': return m
    if a[0]=='catalog':
        L=list(MOVIES.values()) if a[1]=='movie' else [t for t in TV.values() if t['i']<2000]; ex=dict(x.split('=',1) for x in a[3][:-5].split('&') if '=' in x) if len(a)>3 else {}
        if 'search' in ex: return dict(metas=[meta(t) for t in match(ex['search'],L,lambda t:t['name'])[:20]])
        if a[1] not in('movie','series'): return dict(metas=[])
        s=int(ex.get('skip','0')); L=sorted([t for t in L if not ex.get('genre') or ex['genre'] in [G[g] for g in t['g']]],key=lambda t:H(a[2].replace('.json',''),t['i'])); return dict(metas=[meta(t) for t in L[s:s+30]])
    if a[0]=='meta':
        i=a[2][:-5]; t=by_tt(i) if i.startswith('tt') else None
        if i.startswith('kitsu:'): t=TV.get(int(i.split(':')[1])-9000+2000)
        return dict(meta=meta(t,True,i if i.startswith('kitsu') else None)) if t else dict(meta={})
    if a[0]=='stream':
        # The Glass Harbour's neighbours have no sources (3), an addon that fails (4) and one that takes its time (5); 6 is a file no phone can decode.
        i=unquote(a[2][:-5]); of=i.split(':'); t=by_tt(of[0]) or MOVIES[1]; k=[0]
        if t['i']==3: return dict(streams=[])
        if t['i']==4: raise ValueError('made to fail')
        if t['i']==5: time.sleep(25)
        said=t['name'].replace(' ','.').replace("'",'')+('.S%02dE%02d'%(int(of[1]),int(of[2])) if len(of)>2 else '.'+t['date'][:4])
        def r(n,q,sz,g): k[0]+=1; ti=f"{said}.{q}-{g}.mkv"; return dict(name="Lantern\n"+n,title=ti+f"\n💾 {sz}",url="http://10.0.2.2:%d/%s.mkv?n=%d&of=%s"%(PORT,"odd" if t["i"]==6 else "film",k[0],i),behaviorHints=dict(filename=ti,bingeGroup="lantern|"+n+g))
        return dict(streams=[r("4K","2160p.BluRay.REMUX.DV.HDR.HEVC.TrueHD.7.1.Atmos","61.7 GB","TIDELINE"),r("4K","2160p.WEB-DL.DV.HDR.H.265.DDP5.1.Atmos","18.4 GB","QUAY"),r("4K","2160p.WEB-DL.HDR10.H.265.DDP5.1","14.9 GB","LOWLAMP"),r("1080p","1080p.BluRay.x264.DTS-HD.MA.5.1","11.2 GB","TIDELINE"),r("1080p","1080p.WEB-DL.H.264.DDP5.1","6.3 GB","QUAY"),r("1080p","1080p.WEB-DL.H.264.AAC2.0","4.1 GB","LOWLAMP"),r("1080p","1080p.WEBRip.x265.AAC","2.2 GB","SMALL"),r("720p","720p.WEB.x264.AAC","1.6 GB","SMALL"),r("480p","480p.WEBRip.x264","620 MB","SMALL")])
    if a[0]=='addon_catalog': return dict(addons=addons)
    return dict(subtitles=[])
# ---- Stremio
def lib():
    now=time.time(); iso=lambda h:time.strftime('%Y-%m-%dT%H:%M:%S.000Z',time.gmtime(now-h*3600)); out={}
    def put(t,h,pos=0,dur=6720000,vid=None,removed=False,times=0):
        i=tt(t); out[i]=dict(_id=i,name=t['name'],type='movie' if t['k']=='movie' else 'series',poster=f"https://images.metahub.space/poster/small/{i}/img",posterShape='poster',removed=removed,temp=removed,_ctime=iso(h+5),_mtime=iso(h),state=dict(lastWatched=iso(h) if pos or times else None,timeWatched=pos,timeOffset=pos,overallTimeWatched=pos,timesWatched=times,flaggedWatched=1 if times else 0,duration=dur if pos or times else 0,video_id=vid or (i if pos or times else None),watched=None,lastVidReleased=None,noNotif=False),behaviorHints=dict(defaultVideoId=None,featuredVideoId=None,hasScheduledVideos=False))
    put(MOVIES[1],2,2900000); put(TV[1001],5,1500000,2940000,tt(TV[1001])+":2:3"); put(MOVIES[41],20,5200000); put(TV[1004],30,900000,2700000,tt(TV[1004])+":1:2"); put(TV[1007],52,2000000,2700000,tt(TV[1007])+":1:4"); put(TV[1010],60,700000,2700000,tt(TV[1010])+":1:1")
    for n,i in enumerate([3,5,8,13,17,21,27,1002,1003,1005,1009,1013,1016,1022]): put(ALL[i],30+n*50)
    for n,i in enumerate([4,6,9,11,1006,18,22]): put(ALL[i],70+n*90,times=1,removed=n%2==1)
    return out
library=lib(); store={}
def stremio(p,b):
    if p.endswith('/login') or p.endswith('/register'): return dict(authKey="madeup",user=dict(_id="su1",email=b.get('email')))
    if p.endswith('/getUser'): return dict(_id="su1",email="reader@example.org")
    if p.endswith('/datastoreMeta'): return [[k,int(D.datetime.fromisoformat(v['_mtime'].replace('Z','+00:00')).timestamp()*1000)] for k,v in library.items()]
    if p.endswith('/datastoreGet'): return list(library.values()) if b.get('all') and not b.get('ids') else [library[i] for i in b.get('ids',[]) if i in library]
    if p.endswith('/datastorePut'):
        for c in b['changes']: library[c['_id']]=c
        return dict(success=True)
    if p.endswith('/addonCollectionGet'): return dict(addons=addons,lastModified=1)
    if p.endswith('/addonCollectionSet'): addons[:]=b['addons']; return dict(success=True)
    return dict(success=True)
# ---- anime
def ani(i,full=False):
    t=TV[i]; a=ANIME[i-2001]; o=dict(id=7000+i-2000,idMal=5000+i-2000,title=dict(romaji=a[1],english=a[0],native=a[2],userPreferred=a[1]),coverImage=dict(extraLarge=f"https://image.tmdb.org/t/p/w500/p{i}.jpg",large=f"https://image.tmdb.org/t/p/w342/p{i}.jpg"),bannerImage=f"https://image.tmdb.org/t/p/w1280/b{i}.jpg",format="TV",averageScore=int(t['vote']*10),seasonYear=int(t['date'][:4]),countryOfOrigin="JP",description=t['plot'],status="RELEASING" if i in(2002,2003,2004) else "FINISHED",type="ANIME",startDate=dict(year=int(t['date'][:4])))
    if full: o.update(synonyms=["Courier of Stars"],nextAiringEpisode=dict(airingAt=int(time.time())+3*86400,episode=71) if i<2005 else None,stats=dict(statusDistribution=[dict(status=s,amount=n) for s,n in(("CURRENT",48210),("PLANNING",90311),("COMPLETED",120400),("DROPPED",3100),("PAUSED",5200))]),relations=dict(edges=[dict(relationType=k,node=ani(2001+(i-2001+n)%16)) for n,k in((3,"SEQUEL"),(5,"SIDE_STORY"),(7,"PREQUEL"))]),
        characters=dict(edges=[dict(role="MAIN" if n<3 else "SUPPORTING",node=dict(id=400+n,favourites=12000//(n+1),name=dict(full=x),image=dict(large=f"https://image.tmdb.org/t/p/w185/f{60+n}.jpg",medium=None))) for n,x in enumerate(["Hikari Amano","Ren Kuroda","Postmaster Oji","Mio","Captain Sora","The Comet","Granny Tsuki"])]),recommendations=dict(nodes=[]))
    return o
def jik(i): t=TV[i]; a=ANIME[i-2001]; return dict(mal_id=5000+i-2000,title=a[1],title_english=a[0],title_japanese=a[2],type="TV",episodes=12,status="Currently Airing",airing=True,rating="PG-13 - Teens 13 or older",score=t['vote'],scored_by=8000+i,members=90000,synopsis=t['plot'],year=int(t['date'][:4]),aired=dict(**{'from':t['date']+"T00:00:00+00:00"}),genres=[dict(mal_id=1,name="Adventure"),dict(mal_id=2,name="Fantasy")],images=dict(jpg=dict(image_url=f"https://image.tmdb.org/t/p/w342/p{i}.jpg",large_image_url=f"https://image.tmdb.org/t/p/w500/p{i}.jpg"),webp=dict(large_image_url=f"https://image.tmdb.org/t/p/w500/p{i}.jpg")),trailer=dict(youtube_id=None))
anime_of=lambda src,n:{'kitsu':n-9000+2000,'mal':n-5000+2000,'myanimelist':n-5000+2000,'anilist':n-7000+2000}.get(src)
ids_of=lambda i:dict(kitsu=9000+i-2000,anilist=7000+i-2000,myanimelist=5000+i-2000,imdb=tt(TV[i]),themoviedb=i,**{'themoviedb-season':1})
WORDS=["Slow, strange and completely lovely. The last twenty minutes are the best thing I have seen all year.","I didn't expect to care this much about a lamp.","Beautifully shot, but it could lose half an hour in the middle and nobody would notice. Still, the scene on the quay stays with you for days afterwards and I keep telling people about it whether they ask or not.","The keeper was the letter writer all along!","Watched it twice."]
def comments(): return [dict(id=900+n,comment=w,spoiler=n==3,review=False,likes=48-n*9,replies=3 if n==0 else 0,created_at=day(-n*6-1)+"T10:00:00.000Z",user_stats=dict(rating=9-n if n<3 else None),user=dict(username=f"viewer{n}",name=["Mara","tide_watcher","Old Tom","Elin R.","Sam"][n],ids=dict(slug=f"viewer{n}"),images=dict(avatar=dict(full=f"https://image.tmdb.org/t/p/w185/f{30+n}.jpg")))) for n,w in enumerate(WORDS)]
# ---- Harbor's service
S0=dict(users={},tokens={},docs={})
try: S0=json.load(open(KEEP))
except Exception: pass
users,tokens,docs=S0['users'],S0['tokens'],S0['docs']
def keep(): json.dump(S0,open(KEEP,'w'))
asked=[]
class S(BaseHTTPRequestHandler):
    protocol_version='HTTP/1.1'
    def log_message(self,*a): pass
    def out(self,o,c=200,t='application/json',more=None):
        b=o if isinstance(o,bytes) else json.dumps(o,ensure_ascii=False).encode(); asked.append((time.strftime('%H:%M:%S'),c,self.host,self.path[:220]))
        if c>=400: print(*asked[-1],flush=True)
        self.send_response(c); self.send_header('Content-Type',t); self.send_header('Content-Length',str(len(b)))
        for k,v in (more or {}).items(): self.send_header(k,v)
        self.end_headers(); self.wfile.write(b)
    def film(self):
        f=os.path.join(os.path.dirname(KEEP),self.path.split('?')[0].strip('/')); n=os.path.getsize(f); r=re.match(r'bytes=(\d+)-(\d*)',self.headers.get('Range') or ''); a=int(r[1]) if r else 0; z=min(int(r[2] or n-1),n-1) if r else n-1
        self.send_response(206 if r else 200); self.send_header('Content-Type','video/x-matroska'); self.send_header('Accept-Ranges','bytes'); self.send_header('Content-Length',str(z-a+1))
        if r: self.send_header('Content-Range',f'bytes {a}-{z}/{n}')
        self.end_headers()
        if self.command=='HEAD': return
        with open(f,'rb') as o:
            o.seek(a); left=z-a+1
            while left>0 and (b:=o.read(min(65536,left))):
                self.wfile.write(b); left-=len(b)
                if mode.get('drip'): time.sleep(mode['drip'])
    def none(self): self.out(dict(error="not_found",status_message="no stand-in"),404)
    def who(self): return tokens.get((self.headers.get('Authorization') or '')[7:])
    def handle_one_request(self):
        try: super().handle_one_request()
        except (BrokenPipeError,ConnectionResetError): self.close_connection=True
    def go(self,b):
        u=urlparse(self.path); p=u.path; q={k:v[0] for k,v in parse_qs(u.query).items()}; h=self.host=self.headers.get('X-Host') or 'here'
        if p in('/film.mkv','/odd.mkv'): return self.film()
        if h=='here':
            if p=='/debug/asked': n=int(q.get('n','60')); return self.out('\n'.join(' '.join(map(str,x)) for x in asked[-n:]).encode(),t='text/plain')
            if p=='/debug/down': mode['down']=set(x for x in q.get('h','').split(',') if x); return self.out({})
            if p=='/debug/slow': mode['slow']=float(q.get('s','0')); return self.out({})
            if p=='/debug/drip': mode['drip']=float(q.get('s','0')); return self.out({})
            if p=='/debug/docs': return self.out({a:list(d.values()) for a,d in docs.items()})
            if p=='/debug/roster': x=next(iter(users)); d=docs[x]["account:profiles"]; d["value"]["profiles"]+=b; d["rev"]+=1; keep(); return self.out(d)
            if p=='/debug/end': tokens.clear(); return self.out({})
            return self.none()
        if mode['slow']: time.sleep(mode['slow'])
        if '*' in mode['down'] or h in mode['down']: self.close_connection=True; return self.connection.close()
        if h=='image.tmdb.org':
            m=re.match(r'/t/p/(\w+)/([a-z])(\d+)(?:x(\d+)x(\d+))?\.',p)
            if not m: return self.none()
            wide={'original':1280,'h632':421}.get(m[1]) or int(m[1][1:]); k=m[2]; n=int(m[3]); t=ALL.get(n%7000) or ALL.get(n)
            if k in'pt': a=art.get('scene' if k=='t' else 'poster',n,'' if k=='t' else (t['name'] if t else 'Untitled'),min(wide,780),min(wide,780)*3//2)
            elif k=='b': w=min(wide,1280); a=art.get('scene',n,'',w,w*9//16)
            elif k=='s': w=min(wide,780); a=art.get('scene',n*37+int(m[4])*13+int(m[5]),'',w,w*9//16)
            elif k=='f': w=min(wide,420); a=art.get('face',n,'',w,w*3//2)
            elif k=='l': a=art.get('logo',n,t['name'],min(wide,780),0)
            else: a=art.get('mark',n,{8:'Ne',9:'Pr',1:'Ci',2:'Ha',3:'La'}.get(n) or (DIRN[n-4][:2] if 4<=n<4+len(DIRN) else 'Ha'),min(wide,300),min(wide,300))
            return self.out(a[0],t=a[1])
        if h=='images.metahub.space':
            m=re.match(r'/(\w+)/(\w+)/(tt\d+)',p); t=by_tt(m[3]); n=t['i'] if t else H(m[3])%5000
            if m[1]=='logo': 
                if not t: return self.none()
                a=art.get('logo',n,t['name'],600,0)
            elif m[1]=='poster': a=art.get('poster',n,t['name'],340,510) if t else art.get('scene',n,'',340,510)
            else: a=art.get('scene',n,'',1280 if m[2]=='large' else 800,720 if m[2]=='large' else 450)
            return self.out(a[0],t=a[1])
        if h=='api.themoviedb.org': x=tmdb(p[2:],q); return self.out(x) if x is not None else self.none()
        if h=='stremio-addons.net':
            d=directory(p,q); return self.out(d) if d else self.out({},404)
        if h=='v3-cinemeta.strem.io': return self.out(addon(CINE,p))
        if h=='anime-kitsu.strem.fun': return self.out(addon({},p))
        if h in HOSTS: return self.out(addon(HOSTS[h],p))
        if h=='api.strem.io': return self.out(dict(result=stremio(p,b)))
        if h=='graphql.anilist.co':
            v=b.get('variables',{}); Q=b.get('query','')
            if 'MediaListCollection' in Q: return self.out(dict(data=dict(MediaListCollection=dict(lists=[dict(status="CURRENT",name="Watching",isCustomList=False,entries=[dict(media=ani(i),progress=3,score=0) for i in(2002,2005)])]))))
            if 'Viewer' in Q: return self.out(dict(data=dict(Viewer=dict(id=5,name="madeup",avatar=dict(large=None)))))
            if 'Media(' in Q and 'id' in v: i=int(v['id'])-7000+2000; return self.out(dict(data=dict(Media=ani(i,True))) if i in TV else dict(data=dict(Media=None)))
            if 'Page' in Q:
                L=list(range(2001,2017)); pg=int(v.get('page',1)); s=v.get('q')
                if s: L=[i for i in L if s.lower() in ANIME[i-2001][0].lower()]
                L.sort(key=lambda i:H(str(v.get('sort')),i)); ids=v.get('ids')
                if ids: L=[i for i in L if (i-2000+(5000 if 'idMal_in' in Q else 7000)) in ids]
                return self.out(dict(data=dict(Page=dict(media=[ani(i,bool(ids)) for i in L] if pg==1 else [],threads=[],pageInfo=dict(hasNextPage=False)))))
            return self.out(dict(data={}))
        if h in('api.tenrai.org','jikanfortheweebs.midnightignite.me'):
            p=re.sub('^/v\d','',p); m=re.match(r'/anime/(\d+)',p)
            if m: i=int(m[1])-5000+2000; return self.out(dict(data=jik(i))) if i in TV and i>2000 else self.none()
            L=[jik(i) for i in sorted(range(2001,2017),key=lambda i:H(p+u.query.split('page')[0],i)) if not q.get('q') or q['q'].lower() in ANIME[i-2001][0].lower()]
            return self.out(dict(data=L[:int(q.get('limit','25'))] if q.get('page','1')=='1' else [],pagination=dict(has_next_page=False)))
        if h=='relations.yuna.moe':
            # As the real one: whatever a GET asks of /api/ids, it is told about the same show.
            if p=='/api/ids' and self.command!='POST': return self.out(ids_of(2001))
            i=anime_of(*next(iter(b.items()),(None,0))) if p=='/api/ids' else (lambda t:t and t['i'])(by_tt(q.get('id','')) if '/imdb' in p else TV.get(int(q.get('id','0') if q.get('id','0').isdigit() else 0)))
            if not i or i not in TV or i<2001: return self.out([] if '/v2' in p else None)
            return self.out([ids_of(i)] if '/v2' in p else ids_of(i))
        if h=='api.ani.zip':
            k,v=next(iter(q.items())); t=by_tt(v) if k=='imdb_id' else TV.get(int(v)) if k=='themoviedb_id' else TV.get(anime_of(k[:-3],int(v)) or 0)
            if not t or t['i']<2001: return self.none()
            z=t['i']-2000; return self.out(dict(mappings=dict(kitsu_id=9000+z,anilist_id=7000+z,mal_id=5000+z,imdb_id=tt(t),themoviedb_id=str(t['i'])),episodes={}))
        if h=='kitsu.io':
            if 'streaming-links' in p: return self.out(dict(data=[dict(id="1",attributes=dict(url="https://www.crunchyroll.com/"),relationships=dict(streamer=dict(data=dict(id="1"))))],included=[dict(id="1",type="streamers",attributes=dict(siteName="Crunchyroll"))]))
            f=q.get('filter[text]'); L=[i for i in range(2001,2017) if f and f.lower() in ANIME[i-2001][0].lower()]
            return self.out(dict(data=[dict(id=str(9000+i-2000),type="anime",attributes=dict(canonicalTitle=ANIME[i-2001][0],titles=dict(en=ANIME[i-2001][0],en_jp=ANIME[i-2001][1],ja_jp=ANIME[i-2001][2]),posterImage=dict(large=f"https://image.tmdb.org/t/p/w342/p{i}.jpg",original=f"https://image.tmdb.org/t/p/w500/p{i}.jpg"),coverImage=None,synopsis=TV[i]['plot'],startDate=TV[i]['date'],subtype="TV",showType="TV",averageRating="81.2",userCount=9000)) for i in L],included=[]))
        if h in('api.trakt.tv','auth.trakt.tv'):
            if 'device/code' in p: return self.out(dict(device_code="dc",user_code="MADEUP12",verification_url="https://trakt.tv/activate",expires_in=600,interval=2))
            if 'token' in p: return self.out(dict(access_token="ta",refresh_token="tr",expires_in=7776000,created_at=int(time.time()),token_type="bearer",scope="public"))
            if p.startswith('/users/settings'): return self.out(dict(user=dict(username="madeup",name="Made Up",ids=dict(slug="madeup")),account={}))
            if 'comments' in p: return self.out(comments()[:2] if 'replies' in p else comments() if q.get('page','1')=='1' else [])
            m=lambda t:dict(title=t['name'],year=int(t['date'][:4]),ids=dict(trakt=t['i'],slug="x",imdb=tt(t),tmdb=t['i']))
            if '/watchlist' in p: return self.out([dict(rank=n,listed_at=day(-n)+"T00:00:00.000Z",type='movie' if i<1000 else 'show',**{'movie' if i<1000 else 'show':m(ALL[i])}) for n,i in enumerate([7,12,15,1008,1011]) if not re.search('watchlist/(movies|shows)',p) or ('movies' in p)==(i<1000)])
            if '/trending' in p or '/popular' in p: return self.out([])
            if p.startswith('/search'): return self.out([])
            return self.out([] if p.startswith(('/sync','/users','/calendars','/recommendations')) else {})
        if h=='www.omdbapi.com':
            t=by_tt(q.get('i','')); 
            if not t: return self.out(dict(Response="False"))
            return self.out(dict(Response="True",imdbRating=str(t['vote']),imdbVotes="24,113",Metascore="78",Ratings=[dict(Source="Rotten Tomatoes",Value=f"{60+t['i']%39}%")]))
        if h=='api.mdblist.com': return self.out(dict(ratings=[dict(source="popcorn",value=88,score=88),dict(source="letterboxd",value=3.9,score=78),dict(source="metacritic",value=78,score=78),dict(source="trakt",value=82,score=82)],score=81)) if '/imdb' in p else self.out([])
        if h.startswith(('harbor-service','harbor-titles')):
            if p=='/sync/v1/state':
                w=self.who(); return self.out(dict(rev=1,serverTime=day(0)+"T00:00:00Z",docs=list(docs[w].values()))) if w else self.out(dict(error="auth_required"),401)
            if p.startswith('/api/imdb/episodes/'):
                t=by_tt(p.split('/')[-1]); return self.out(dict(ratings={f"{s}:{e['episode_number']}":e['vote_average'] for s,_ in t['ns'] for e in episodes(t,s)} if t and t['k']=='tv' else {}))
            if p.startswith('/api/simkl/ratings'): return self.out(dict(ratings={}))
            if p.startswith('/rank'): return self.none()
            if self.command=='GET': return self.none()
            session=lambda a:(lambda t:(tokens.__setitem__(t,a),keep(),dict(token=t,refresh="r-"+t,user=dict(id=users[a]["id"],username=a)))[2])(secrets.token_hex(8))
            if p.endswith('/register'):
                a=b['username']
                if a in users: return self.out(dict(error="username_taken"),409)
                users[a]=dict(id="u"+secrets.token_hex(4),key=b['authKey']); docs[a]={}; return self.out({**session(a),"recoveryCode":"HARBR-TEST2-LIGHT-HOUSE"})
            if p.endswith('/login'): a=b['username']; return self.out(session(a)) if users.get(a,{}).get('key')==b.get('authKey') else self.out(dict(error="bad_credentials"),401)
            if p.endswith('/token/refresh'):
                a=tokens.get(b.get('refresh','')[2:]); return self.out(session(a)) if a else self.out(dict(error="refresh_invalid"),401)
            w=self.who()
            if p=='/sync/v1/push':
                if not w: return self.out(dict(error="auth_required"),401)
                r=[]
                for x in b['writes']:
                    k=x['key']; c=docs[w].get(k); rev=c['rev'] if c else 0
                    if rev!=x['baseRev']: r.append(dict(key=k,ok=False,current=c or dict(key=k,rev=0,at="",value=None))); continue
                    if x.get('clear'): docs[w].pop(k,None); r.append(dict(key=k,ok=True,rev=0)); continue
                    docs[w][k]=dict(key=k,rev=rev+1,at=day(0)+"T00:00:00Z",value=x['value']); r.append(dict(key=k,ok=True,rev=rev+1))
                keep(); return self.out(dict(results=r))
            return self.out({})
        self.none()
    def do_GET(self): self.go({})
    def do_HEAD(self): self.go({})
    def do_POST(self):
        raw=self.rfile.read(int(self.headers.get('Content-Length') or 0)) or b'{}'
        try: b=json.loads(raw)
        except Exception: b={}
        self.go(b)
    do_PUT=do_DELETE=do_PATCH=do_POST
if __name__=='__main__':
    ThreadingHTTPServer.request_queue_size=64
    print('ready',flush=True); ThreadingHTTPServer(('127.0.0.1',PORT),S).serve_forever()
