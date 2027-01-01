# Změny

Všechny podstatné změny aplikace. Formát vychází z [Keep a Changelog](https://keepachangelog.com/cs/1.1.0/),
verze se číslují podle [Semantic Versioning](https://semver.org/lang/cs/). Aktuální verze je v souboru `VERSION`.

## [Unreleased]

### Přidáno
- Připojení k více počítačům najednou. Karta je přihlašuje jedno po druhém, PIN se zadává pro každé zvlášť a okno PINu
  ukazuje, pro které připojení je.
- Přepínání mezi vzdálenými plochami tlačítky s názvy připojení v záhlaví okna (na Linuxu v liště připojení), nebo
  zkratkou levý Control + Option + Shift + N (na Linuxu Ctrl + Alt + Shift + N).
- Tlačítko **Zobrazit Distanto** ve vzdálené ploše (také zkratka s písmenem H).
- Seznam připojení ukazuje ikonou, které je připojené, připojuje se nebo skončilo chybou. Poklepáním se připojíte nebo
  zobrazíte jeho plochu.
- Kliknutí pravým tlačítkem v seznamu připojení otevře nabídku: připojit, zobrazit plochu, odpojit, upravit, duplikovat
  a smazat. Ve volném místě pod připojeními nabídne nové připojení a import.
- Duplikování připojení, z nabídky i z úprav připojení.
- Mac: nabídka ikony v Docku ukazuje všechny otevřené plochy.
- Distanto řekne, když kartu právě používá jiné připojení nebo program.

### Změněno
- Seznam připojení jde používat i během připojení: vybírat, přidávat, importovat a upravovat (kromě toho, které běží).
- Každé připojení má svůj log a uchovává se jich deset (dřív pět).
- Dvě připojení, která se liší jen názvem, už nejde uložit. Distanto řekne, které připojení má stejné nastavení.
- Linux: zavření okna Distanto se během připojení nejdřív zeptá a pak připojení ukončí.
- Když Windows ukončí relaci kvůli vypnutí, restartu nebo limitu nečinnosti, Distanto to srozumitelně napíše.

### Opraveno
- Mac: karta nebo token, které po probuzení počítače přestaly odpovídat, se samy obnoví. Už je není potřeba
  vytahovat a znovu zasouvat.
- Mac: karta, která po probuzení počítače přestala odpovídat, se obnoví i v připojené vzdálené ploše. Dřív Windows
  hlásily chybu komunikace s kartou.
- Mac: když se vzdálená plocha po probuzení počítače obnovuje, nevadí jí karta, která přestala odpovídat. Dřív se
  obnovení nepodařilo a bylo potřeba připojit se znovu.
- Mac: když systém nevydá certifikáty z vložené karty, Distanto si je přečte přímo přes software karty. Začne s tím
  nejpozději po 10 sekundách.
- Připojení počká na kartu, kterou zrovna používá jiný program. Dřív skončilo hlášením, že na kartě není certifikát.
- Krátká porucha čtení karty před ověřením PINu už připojení neukončí. PIN se přitom nikdy neposílá znovu.
- Mac: uspání počítače už nezpůsobí zbytečný reset karty, se kterou pracuje vzdálená plocha.
- Zamčená vzdálená plocha se už nezasekne při čtení karty, když ji používá víc programů najednou.
- Mac: po probuzení počítače se karta neresetuje, dokud vzdálená plocha znovu nekomunikuje.
- Zamčená vzdálená plocha už po resetu karty jiným programem nehlásí, že na kartě není certifikát.
- Problém s kartou se ukazuje jen jednou. Chyba posledního připojení „Na kartě nebyl nalezen certifikát“ zmizí,
  jakmile karta zase funguje.
- Mac: když software karty po svém pádu systému neodpovídá, okno Distanto se ukáže hned a nezamrzne. Certifikáty si
  pak Distanto přečte přímo přes software karty.
- Mac: po zasunutí karty nebo tokenu se hned ukáže „Načítám kartu…“, dřív to někdy chvíli trvalo.
- Po vytažení karty během jejího načítání se kolečko hned zastaví a karta zasunutá znovu na nic nečeká.
- Vytažení karty během její kontroly už nezpůsobí hlášení, že se Distanto neočekávaně ukončilo.
- Linux: po skončení připojení se výsledek ukáže hned a v logu nechybí poslední řádky.
- Mac: Distanto už neradí instalovat software karty, když nainstalovaný software kartu zná.
- Mac: vzdálená plocha se už neukončí chybou, když Windows pracují s kartou z více programů najednou.
- Připojení další vzdálené plochy už neskončí hned chybou, když karta na chvíli neodpoví, protože s ní pracuje jiná
  připojená plocha. Distanto to ještě jednou zkusí, PIN se přitom znovu neposílá.

### Zabezpečení
- Když se PIN karty změní, zatímco je otevřeno více vzdálených ploch, karta se při jejich obnovení nezablokuje. Starý PIN
  zkusí nejvýš jedna plocha, ostatní požádají o nové připojení.
- PIN se použije jen pro kartu s certifikátem, který Distanto pro připojení vybralo. Jiné kartě ve čtečce se nepošle.
- Do logu se už nemůže dostat část příkazu pro kartu, kterému klient nerozuměl.
- Linux: složky s připojeními a logy může otevřít jen váš uživatelský účet.
- Aktualizovaný přibalený klient FreeRDP 3.35.1 a MIT Kerberos 1.22.5 s bezpečnostními opravami.
- Mac: aktualizace aplikace používají Sparkle 2.11.2. Opravuje chybu, kvůli které mohl jiný program v počítači zneužít
  aktualizaci schvalovanou správcem.
- Linux: aktualizované knihovny pro práci s certifikáty.

### Odebráno
- Mac: přechod ze starší aplikace CardGate (verze 0.7.4 a starší). Kdo ji ještě má, stáhne si Distanto ručně a připojení
  v něm zadá znovu.

## [0.8.2] - 2026-12-16

Opravné vydání pro Linux: Distanto jde znovu spustit a připojit na novějších systémech (např. Ubuntu 26.04 a 26.10)
a na Fedoře se aktualizace v aplikaci Software ukazuje jako Distanto. Na Macu se nic nemění.

### Opraveno
- Linux (např. Ubuntu 26.04 a 26.10): aplikace se už neukončí chybou `_MultiHandle deallocated` hned po spuštění
  (při kontrole nové verze) ani při ověření brány před připojením.
- Linux (Fedora): aplikace Software ukazuje aktualizaci Distanta jako Distanto, ne schovanou mezi aktualizacemi
  systému.

## [0.8.1] - 2026-12-10

Opravné vydání pro Mac i Linux: rychlé odpojení po přihlášení kartou, okno vzdálené plochy na displeji, kde je
Distanto, klávesové zkratky pro měřítko plochy, na Macu kopírování souborů přes schránku a na Linuxu upozornění
na novou verzi. Přibalený FreeRDP, OpenSSL a SDL jsou aktualizované s bezpečnostními opravami.

### Přidáno
- Linux: Distanto se jednou denně podívá na GitHub, zda vyšla nová verze, a jednou na ni upozorní (nainstaluje se
  s aktualizacemi systému). Nic o vás neodesílá; vypnout to jde v Nastavení.
- Klávesové zkratky pro měřítko vzdálené plochy: levý Control + Option + Shift (na Linuxu Ctrl + Alt + Shift)
  a **+** / **−** zvětší či zmenší měřítko o krok, **0** vrátí měřítko z nastavení připojení (i na numerické
  klávesnici). Jsou i v okně klávesových zkratek.
- Mac: soubory jdou kopírovat přes schránku mezi Macem a Windows oběma směry (zkopírovat ve Finderu, vložit
  v Průzkumníku Windows a naopak).

### Změněno
- Soubor pro Mac ve vydání se jmenuje `Distanto-X.Y.Z-macOS-arm64.zip` (systém a procesor v názvu jako u linuxových
  balíčků).
- Mac: automatická kontrola aktualizací (jednou denně) je zapnutá od začátku – Distanto se už při druhém spuštění
  neptá. Vypnout jde v Nastavení; kdo ji dřív odmítl, tomu zůstane vypnutá.

### Opraveno
- Odpojení po přihlášení do Windows kartou (NLA) občas trvalo 5 sekund a Distanto pak program vzdálené plochy
  ukončilo násilím: Windows nechal kartu rozpracovanou a odpojení na ni čekalo. Teď se ukončí hned a karta
  se při odpojení vrátí do výchozího stavu.
- Mac: okno vzdálené plochy se otevře na displeji, kde je hlavní okno Distanta, a s velikostí podle něj. Dřív se otevíralo
  vždy na hlavním displeji, takže s monitory jiné velikosti nebo orientace (např. monitor na výšku) nesedělo nebo se nevešlo.
- Linux (Fedora): Distanto mohlo při ukončení spadnout a systém pak hlásil chybu aplikace.
- Linux: tlačítko Do okna v liště připojení ani klávesová zkratka celé obrazovky napoprvé nic neudělaly, když se
  celá obrazovka zapnula přes správce oken (jeho zkratkou nebo nabídkou okna).
- Linux: nabídka podpory autora má okraje a tlačítko jako ostatní upozornění (text byl nalepený na okraj rámečku).

### Zabezpečení
- Aktualizovaná přibalená knihovna OpenSSL 4.1.1 (bezpečnostní opravy TLS a čtení certifikátů).
- Aktualizovaný přibalený klient FreeRDP 3.34.2 (řada bezpečnostních oprav, mj. brány, přesměrování karty
  a schránky) a knihovna SDL 3.4.22.

## [0.8.0] - 2026-12-04

Distanto je nově i pro Linux – se stejným připojením přes bránu s kartou jako na Macu a s aktualizacemi
přes systém. Na Macu jdou soubory .rdp otevřít přímo z Finderu a stav karty je srozumitelnější.

### Přidáno
- **Verze pro Linux** (Ubuntu 24.04 a novější, Linux Mint 22, Fedora 45, RHEL / AlmaLinux / Rocky Linux 10;
  64bitový procesor Intel či AMD) se stejnými funkcemi jako na Macu. Balíčky .deb a .rpm přidají do systému repozitář
  Distanta podepsaný klíčem projektu – další verze pak přicházejí s aktualizacemi systému (apt, dnf).
- Soubor `.rdp` jde otevřít přímo z Finderu (Otevřít v aplikaci → Distanto, nebo dvojklikem, pokud Distanto
  je pro soubory .rdp nastavené jako výchozí aplikace): otevře se nastavení připojení vyplněné ze souboru, stejně jako
  po importu. Během připojení nebo při otevřeném nastavení připojení Distanto řekne, proč soubor teď neotevře.

### Změněno
- Když je karta ve čtečce, ale nainstalovaný software ke kartě ji nepřečte (např. předinstalovaný OpenSC místo software
  od vydavatele karty), Distanto řekne „Vloženou kartu nelze přečíst“ a poradí, co dělat (dřív „Vložte kartu
  nebo token“). Hlášky o chybějícím software ke kartě už neodkazují na konkrétní software, jen radí nainstalovat ten ke
  své kartě.
- Dokud ovladač karty kartu po spuštění nebo vložení ověřuje, je u ní „Ověřuji…“ místo „Připravena“ (na Macu se jméno
  z karty objeví hned, ověření trvá několik sekund). Připojit lze i během ověření.
- Nabídka měřítka v liště okna vzdálené plochy končí na 300 % jako nabídka v nastavení připojení (dřív až 500 %).
- Obrázek monitoru s kartou (na uvítací obrazovce a v přehledu připojení) má zvýrazňovací barvu systému, stejně jako
  tlačítka vedle něj (Nastavení systému → Vzhled → Zvýrazňovací barva; dřív vždy modrý).

### Opraveno
- Když během zadávání PINu vytáhnete kartu ze čtečky, se kterou se připojujete (nebo odpojíte token), okno PINu se
  hned zavře a Distanto řekne proč; dřív okno dál čekalo na PIN, dokud po čase nezmizelo samo.
- Když připojení selže až při zapínání kanálů (schránka, zvuk, displej), klient vzdálené plochy už při ukončení nespadne
  a Distanto ukáže skutečnou chybu připojení.
- Záznam prvního připojení k počítači už nehlásí, že se jeho certifikát změnil a že vás může někdo odposlouchávat:
  certifikát se při prvním připojení teprve ukládá, záznam to teď řekne jedním řádkem s jeho otiskem. Skutečně změněný
  certifikát Distanto dál odmítne a zeptá se. Brána, jejíž certifikát systém nepovažuje za důvěryhodný, se v záznamu už
  také nehlásí jako změněná, ale jako nedůvěryhodná.
- Po smazání připojení, které bylo vybrané jen proto, že bylo první v seznamu, se pro nově vybrané
  připojení znovu načte modul karty a ověří brána (dřív zůstal stav brány z předchozího připojení).
- Datum platnosti certifikátu (v přehledu připojení i na uvítací obrazovce) a procenta měřítka v záznamu připojení se píší podle
  jazyka aplikace (dřív podle regionu systému, takže česká věta mohla mít anglický formát a naopak).
- Když se karta vyjme nebo vymění během její kontroly (pár sekund po vložení), výsledek té kontroly se už nepoužije:
  připojení počká na kontrolu karty, která je ve čtečce teď (dřív mohlo převzít čtečku vyjmuté karty).
- Po vložení karty nebo probuzení Macu se karta kontroluje jen jednou; dřív se někdy kontrolovala dvakrát
  za sebou a připojení na to čekalo o několik sekund déle.
- Text, který vypíše ovladač karty, už nenaruší zadání PINu ani kontrolu karty.
- Chyba posledního pokusu o připojení se ukazuje jen u připojení, které se zkoušelo; po výběru jiného připojení
  už není vidět jeho cizí chyba s nepasující radou.

## [0.7.5] - 2026-11-28

CardGate se nově jmenuje Distanto a má novou licenci. Aktualizace sama nainstaluje Distanto a převezme
všechna připojení a nastavení; jinak se nic nemění.

### Změněno
- Aplikace se jmenuje **Distanto** (dříve CardGate) – název CardGate už používá jiný produkt. Jinak se nic
  nemění. Stávající instalace se aktualizují samy: aktualizace nainstaluje Distanto, při prvním spuštění
  převezme připojení, nastavení, certifikáty počítačů a logy a starou aplikaci přesune do Koše. Kdo měl
  aplikaci v Docku, přidá tam Distanto znovu.
- Licence: od této verze PolyForm Shield 1.0.0 – Distanto smí kdokoli zdarma používat, zkoumat
  a upravovat, ne však nabízet nebo prodávat jako vlastní či konkurenční produkt. Dřívější verze zůstávají
  pod Apache License 2.0.
- Pro správce: předvolby mají novou doménu `io.github.jk-sw.distanto` (dříve `io.github.jk-sw.cardgate`);
  konfigurační profily (MDM) je potřeba převést. Repozitář je nově na https://github.com/JK-SW/Distanto.

## [0.7.4] - 2026-11-26

Srozumitelnější log a důvody selhání připojení, archiv logu k odeslání bez úprav, měřítko plochy přímo
v záhlaví okna a oprava pádu při obnovení připojení bez karty.

### Přidáno
- Tlačítko **Uložit log…** v okně logu uloží archiv ZIP s důležitými zprávami, celým logem a anonymními
  diagnostickými údaji (verze aplikace a macOS, model Macu, displeje, software a typ karty, nastavení
  připojení bez adres). Jména počítače a brány, název připojení a účet Windows jsou v archivu nahrazené
  `***`, takže ho lze poslat bez úprav. **Kopírovat log** zkopíruje to, co okno právě ukazuje.
- Záhlaví okna vzdálené plochy ukazuje měřítko plochy (např. 150 %): lupami ho zmenšíte nebo zvětšíte,
  kliknutím na číslo vyberete ze seznamu. Windows ho změní hned, bez odpojení. Tlačítko vedle otevře
  log připojení.

### Změněno
- Přehlednější log připojení: ve výchozím zobrazení **Důležité** ukazuje srozumitelně průběh připojení
  a jen skutečné problémy – varování oranžově (např. zabezpečení RDP se starším šifrováním RC4, výpadek
  sítě), chyby červeně. Zobrazení **Podrobnosti** ukazuje všechny řádky logu, známé neškodné zprávy šedě.
- Srozumitelnější důvody, proč se připojení nezdařilo nebo skončilo – v hlavním okně (s doporučeným krokem)
  i v logu, např. zakázaný nebo zablokovaný účet, brána nepovoluje připojení k tomuto počítači, brána je
  dočasně nedostupná, počítač nemá licenci pro vzdálenou plochu, čas na Macu se liší od času v doméně nebo
  doména počítač nezná. Zablokovaný účet ani odmítnutý certifikát karty už automatiku nepřepnou
  na připojení bez NLA (Windows je odmítne i bez něj).
- Log připojení zaznamená, když brána ukončí spojení po vypršení povolené doby a když selže přehrávání
  zvuku. Technické zprávy, které jen doprovázejí jinou chybu, zůstávají jen v Podrobnostech.
- Log připojení zaznamená vyjmutí karty ze čtečky a její vrácení. Když se obnovení připojení nezdaří
  kvůli kartě (např. není ve čtečce), řekne to místo technických hlášení.

### Opraveno
- Když se obnovovalo připojení bez karty ve čtečce, program vzdálené plochy mohl spadnout
  („Připojení se nezdařilo (signal 11)“). Pokud program přesto neočekávaně skončí, CardGate to řekne
  srozumitelně.
- Když se USB token rychle vytáhl a hned zasunul, CardGate ho někdy přestal vidět (nezaznamenal jeho vrácení).

## [0.7.3] - 2026-11-23

Výběr displeje pro celou obrazovku a opravy klávesnice a zobrazení: ⌘Tab a zkratky Macu už nezasahují
do Windows a na MacBooku s výřezem v displeji už není hlavní panel Windows useknutý.

### Přidáno
- Volba **Zobrazit na** v nastavení připojení: u celé obrazovky s více displeji vyberete, na kterém se vzdálená
  plocha otevře (výchozí je hlavní displej). Když zvolený displej není připojený, otevře se na hlavním.

### Opraveno
- Přepnutí do jiné aplikace přes ⌘Tab (nebo jinak se stisknutou ⌘) už ve Windows neotevře nabídku Start (#36).
- Zkratky Macu ⌘M, ⌘H, ⌘⌥H, ⌘W a ⌘⌃F už se neposílají do Windows (např. ⌘M kromě minimalizace okna
  minimalizovalo i všechna okna ve Windows) (#36).
- Na celé obrazovce Macu s výřezem v displeji (MacBook Pro, MacBook Air) už není dolní okraj vzdálené plochy
  s hlavním panelem useknutý – ani na přihlašovací obrazovce, ani na počítačích, které velikost po přihlášení
  neupraví (#28).

## [0.7.2] - 2026-11-21

Přihlášení do Windows jménem a heslem pro počítače, kde Windows kartu nepřijme, a přehlednější nastavení
připojení s méně používanými volbami ve sbalené části Pokročilé.

### Přidáno
- Volba **Přihlášení do Windows** v nastavení připojení: **Kartou** (výchozí, jako dosud) nebo **Jménem
  a heslem** pro počítače, kde Windows přihlášení kartou nepřijme a před přihlašovací obrazovkou ukazuje
  chybu. K bráně (a s NLA k počítači) přihlašuje dál karta, Windows ale ukáže svou přihlašovací obrazovku
  a zeptá se na heslo; PIN Windows nedostane. Karta zůstane ve Windows k dispozici.

### Změněno
- Přehlednější nastavení připojení: související volby jsou u sebe (schránka, zvuk a posouvání myší v části
  Sdílení a ovládání) a ty, které se mění jen výjimečně (certifikát karty, zabezpečení, přihlášení do Windows,
  modul karty), jsou ve sbalené části **Pokročilé**. Otevře se sama, pokud je v ní něco nastaveno. Vysvětlení
  k volbám se ukáže po najetí myší.
- U počáteční velikosti okna je vidět, co znamená Automaticky (80 % obrazovky).

## [0.7.1] - 2026-11-20

Rychlejší a bezpečnější přihlášení kartou k počítači (NLA): připojení je zhruba o půl minuty kratší,
obnovený certifikát počítače se přijme sám a PIN nikdy nemůže odejít v odpovědi NTLM.

### Změněno
- S NLA se obnovený certifikát počítače přijme automaticky: Windows si ho zhruba po půl roce obnovuje
  a CardGate dřív připojení zastavil s hláškou „Certifikát počítače se změnil“. Nový certifikát se uloží,
  až když počítač při přihlášení kartou (Kerberos) prokáže, že je to stále on; jinak hláška zůstává.
- Rychlejší připojení s NLA (zhruba o půl minuty): karta se při přihlášení k počítači nečte znovu (použije se
  certifikát přečtený pro bránu) a přihlášení kartou ke Kerberosu proběhne jednou, ne dvakrát.

### Zabezpečení
- Přihlášení kartou k počítači (NLA) používá jen Kerberos. Dřív mohl klient při selhání Kerberosu nebo na
  žádost počítače zkusit NTLM a poslat odpověď odvozenou z PINu, ze které by šlo PIN zjistit.

## [0.7.0] - 2026-11-20

Připojení i k počítačům, které vyžadují TLS nebo ověření na úrovni sítě (NLA). S NLA stačí jeden PIN
pro bránu, počítač i Windows a spojení mezi bránou a počítačem je šifrované TLS místo RC4. V nastavení
připojení přibyla volba Zabezpečení; výchozí Automaticky vybere to nejsilnější, které počítač přijme.

### Přidáno
- Připojení i k počítačům, které vyžadují TLS nebo ověření na úrovni sítě (NLA). V nastavení připojení je
  nová volba Zabezpečení: Automaticky (výchozí) použije nejsilnější zabezpečení, které počítač přijme, zapamatuje
  si ho a zhruba po měsíci zkusí, zda počítač nepřijme silnější; v závorce ukazuje, co se právě používá. Lze
  zvolit i NLA, TLS nebo Zabezpečení RDP.
- S NLA stačí jeden PIN: přihlásí vás k bráně, k počítači (Kerberos přes KDC proxy brány) i do Windows.
- Srozumitelné hlášky: účet nemá oprávnění k počítači, přihlášení kartou k počítači (NLA) se nepovedlo,
  počítač nabízí jen slabší zabezpečení, certifikát počítače se změnil. Dřív nevysvětlené ukončení spojení
  bránou (např. „exit status 131“) se hlásí srozumitelně: počítač nepřijímá Zabezpečení RDP, nebo je nedostupný.
- Když automatické zabezpečení narazí na NLA, které s kartou nejde (např. brána nemá KDC proxy), další
  připojení po dobu týdne proběhnou bez NLA jako dosud. Počítač, který NLA vyžaduje, nabídne „Zkusit znovu s NLA“.
- Kořenová certifikační autorita karty (pro NLA) se stáhne podle adres v certifikátu karty a uloží, takže NLA
  funguje i tam, kde ji stáhnout nejde (např. mimo síť organizace).

### Změněno
- Aplikace obsahuje klientské knihovny MIT Kerberos. Používá jen vlastní nastavení Kerberosu, nastavení
  Kerberosu na Macu ani jeho lístky neovlivní.
- Okno O aplikaci: tlačítko s licencemi přibalených knihoven se jmenuje krátce „Licence komponent“
  (dřív se název nevešel celý).

### Zabezpečení
- Spojení mezi bránou a počítačem je u TLS a NLA šifrované TLS místo RC4 (Zabezpečení RDP); NLA navíc ověří
  počítač i uživatele přes Kerberos. Certifikát počítače se při prvním připojení zapamatuje a jeho změna
  připojení zastaví. Nový certifikát lze přijmout tlačítkem „Důvěřovat novému certifikátu“ – přijme se jen
  certifikát s otiskem SHA-256 uvedeným v hlášce. Certifikát brány musí být jako dosud důvěryhodný.
- Automatické zabezpečení nikdy potichu nepřejde na slabší: když počítač dřív přijímal TLS nebo NLA a teď
  nabízí jen slabší zabezpečení, CardGate se zeptá.

## [0.6.1] - 2026-11-19

Bezpečnostní aktualizace přibaleného FreeRDP a oprava, kvůli které se Windows ve vzdálené ploše
občas po napsání písmene L uzamkl.

### Změněno
- Hlavní okno: ikona s názvem a adresou počítače je vystředěná nad přehledem, srdíčko v nabídce
  podpory je větší a svisle vystředěné.
- Přibalená knihovna SDL aktualizována na 3.4.20.

### Opraveno
- Ve vzdálené ploše se Windows občas po napsání písmene L uzamkl: klávesa ⌘ (ve Windows klávesa
  Win) zůstala ve Windows „stisknutá“, typicky po odpojení zkratkou ⌘Q, takže L se při dalším
  připojení vyhodnotilo jako Win+L. CardGate teď klávesy před odpojením uvolní, při připojení
  srovná jejich stav a uvolní i klávesu, jejíž uvolnění se cestou ztratilo.

### Zabezpečení
- Přibalený FreeRDP aktualizován na 3.33.1 (opravy 11 bezpečnostních chyb).

## [0.6.0] - 2026-11-17

Nový vzhled hlavního okna se seznamem připojení a přehledem karty a brány, připojení, které se samo
udrží a po krátkém výpadku sítě obnoví bez nového PINu, dotaz před odpojením a řada oprav
a bezpečnostních vylepšení.

### Přidáno
- **Udržování a obnovení připojení** (Nastavení, výchozí zapnuto): CardGate posílá bráně udržovací
  zprávy, takže připojení v klidu už po několika minutách nespadne, a po krátkém výpadku sítě se
  připojí znovu sám, bez nového PINu. Během obnovování je nad plochou okénko „Připojení se přerušilo.
  Obnovuji…“ s tlačítkem Odpojit.
  Kartu přitom použije jen u brány se stejným certifikátem, jaký CardGate ověřil před připojením.
- **Mac během připojení neusne při nečinnosti** (Nastavení, výchozí zapnuto); displej přitom zhasne podle
  nastavení macOS, zavření víka nebo ruční uspání Mac uspí i tak. Okno vzdálené plochy už zhasnutí
  displeje nebrání.
- **Dotaz před odpojením** (Nastavení, výchozí zapnuto): zavření okna vzdálené plochy nebo ⌘Q v něm se
  nejdřív zeptá. Odpojit v CardGate a v Docku se neptá.

### Změněno
- **Nový vzhled hlavního okna**: připojení jsou v seznamu vlevo (každé s vlastním tlačítkem Upravit),
  pod ním stav karty, Nové připojení a import `.rdp`. Vpravo je vybrané připojení s přehledem
  karty, brány a platnosti certifikátu, průběh připojování po krocích (klient, PIN, brána, počítač)
  a upozornění s doporučeným krokem. Log připojení a Klávesové zkratky mají tlačítka v liště. Okno
  je širší a dá se zvětšit, nový obrázek monitoru s kartou, vzhled laděný i pro tmavý režim.
- Nové připojení se ve výchozím nastavení otevře **na celou obrazovku** (dřív v okně). Uložená
  připojení si svou volbu ponechají; soubor .rdp bez určeného režimu se otevře na celou obrazovku jako v mstsc.
- Záznam připojení se nově jmenuje **Log připojení** (menu Okno), aby nepůsobil dojmem, že se
  připojení nahrává.
- Během navazování připojení je místo tlačítka Odpojit tlačítko **Zrušit**. Pokus ukončí hned, i když
  se čeká na kartu, bránu nebo zadání PINu (okno PINu se zavře), a během ukončování ukazuje „Ruším…“.
  Odpojit je až u připojené plochy.
- Brána (RD Gateway) je u připojení povinná: chrání spojení i PIN. U připojení bez brány uloženého starší
  verzí hlavní okno upozorní a nabídne Upravit připojení (Připojit není dostupné); import souboru `.rdp` bez brány otevře nastavení k doplnění.
- Nové připojení a import `.rdp` nejsou dostupné, dokud běží připojení.
- Adresa počítače a brány smí obsahovat podtržítko a končit tečkou (`pc_01.example.com.`).

### Opraveno
- Klient vzdálené plochy, který nereaguje, se po Zrušit nebo Odpojit po několika sekundách ukončí
  vynuceně. Dřív zůstala aplikace trvale ve stavu „připojuji“.
- Při ukončení CardGate během připojení aplikace počká, než se klient opravdu ukončí. Klient, který
  zůstal běžet po pádu nebo vynuceném ukončení CardGate, se při dalším spuštění ukončí.
- Neočekávaný pád klienta během připojení se hlásí jako chyba, ne jako běžné odpojení.
- Neúspěšná kontrola certifikátu brány a chyba při spuštění klienta se zpracují stejně jako ostatní
  konce připojení (okno CardGate se vrátí do popředí, po chybě se znovu ověří dostupnost brány).
- Plný disk při zápisu logu připojení už aplikaci neshodí.
- Minimalizace nebo obnovení okna vzdálené plochy během výpadku sítě už klienta nezasekne. Klient,
  kterému selže zpracování událostí okna, relaci ukončí, místo aby zůstal viset s nereagujícím oknem.
- Poškozený soubor s připojeními se už při dalším uložení nepřepíše: nečitelný soubor se odloží
  jako záloha, jedno poškozené připojení nezablokuje ostatní a soubor z novější verze CardGate zůstane
  beze změny. Soubor se navíc už nezapisuje při každém spuštění.
- Chyba při ukládání nastavení klienta nebo nepoužitelná cesta k modulu karty se hlásí vlastní
  srozumitelnou hláškou, ne „Aplikace je neúplná“. Hláška u karty s více certifikáty radí vybrat
  certifikát v nastavení připojení.
- Druhá spuštěná kopie CardGate jen přepne na tu, která už běží.
- Kontrola brány před připojením už nezablokuje funkční bránu: přesměrování na jinou adresu, přerušené
  spojení nebo nestandardní nastavení TLS rozhodne až samotné připojení.
- Brána, které důvěřuje jen tento Mac (např. vlastní certifikát organizace v klíčence), má vlastní hlášku:
  CardGate přijímá jen certifikáty od veřejných certifikačních autorit; jinak může jít o odposlech.
- Spojení, které se nepodaří navázat s bránou nebo se přeruší během přihlašování k ní, se hlásí jako
  nedostupná brána nebo přerušené připojení, ne jako nedostupný počítač.
- Zaseknutá kontrola karty se po 15 sekundách ukončí, takže Připojit už nezůstane trvale nedostupné.
- S více kartami (nebo kartou s více PINy) okno PINu bere délku PINu a varování „poslední pokus“ z karty
  s vybraným certifikátem, ne z první nalezené.
- Neexistující modul karty nastavený v připojení se hlásí i s cestou a radou, ne jako „Software pro
  čipovou kartu nebyl nalezen“.
- Okno logu připojení u dlouhého připojení dál posouvá na konec a nezpomaluje.
- Karta s jiným než RSA klíčem (např. ECC) má vlastní srozumitelnou hlášku místo „Připojení se nezdařilo“.

### Zabezpečení
- Klient vzdálené plochy dostává z prostředí aplikace jen nezbytné proměnné. Proměnné pro logování
  (`WLOG_*`), úložiště certifikátů OpenSSL (`SSL_CERT_*`) ani načítání knihoven (`DYLD_*`) ho už
  neovlivní.
- Okno PINu a aplikace reagují jen na zprávy svého vlastního klienta, ne jiné kopie nebo jiného procesu.
- Nastavení připojení otevřené importem souboru `.rdp` varuje, ať se připojujete jen k adresám od svého
  IT oddělení (vzdálený počítač může během připojení používat vaši kartu).
- Modul karty (PKCS#11) se bez dotazu načte, jen když je podepsaný certifikátem Developer ID. Jiný modul
  (i upravený a znovu podepsaný nebo bez podpisu) se použije až po výslovném potvrzení a při každé změně
  souboru se CardGate zeptá znovu. Modul s porušeným podpisem se nenačte.
- Adresy brány a počítače už nejsou čitelně v systémovém protokolu, celý příkaz je jen v logu připojení.
- PIN odmítnutý kartou se už nikdy znovu nepoužije, ať middleware chybu hlásí jakýmkoli kódem (dřív jen
  pět známých kódů). Když karta přihlášení odmítne bez udání důvodu, CardGate to hlásí jako „Karta
  přihlášení odmítla“ (PIN mohl být chybný, nebo selhala karta či čtečka).
- Přihlášení kartou k bráně se zastaví, když nejde ověřit, že vnitřní spojení vede k téže bráně
  (dřív by se v tom případě pokračovalo bez kontroly).
- Vydávání je oddělené od podepisování aktualizací. Sestavení a nástroje pro něj nemají přístup ke
  klíči, kterým se aktualizace podepisují. Podpis provede samostatný krok, který nic neinstaluje
  a podpis ověří veřejným klíčem v aplikaci. Vydat jde jen z hlavní větve a jen se sestavením, které
  má vyšší číslo než poslední vydání (jinak by se aktualizace nenabídla).
- Nové verze přibalených knihoven se každý týden kontrolují automaticky. Postup pro neveřejné
  hlášení zranitelností popisuje `SECURITY.md`.
- Návod uvádí, že brána musí mít certifikát od veřejně důvěryhodné certifikační autority.
  Certifikát vnitřní (firemní) autority CardGate nepřijme.

## [0.5.0] - 2026-11-12

Měřítko vzdálené plochy v nastavení, správné rozložení a měřítko na více monitorech, návrat
minimalizovaného okna a předvyplněné jméno ve tvaru UPN při přihlášení heslem.

### Přidáno
- Měřítko vzdálené plochy v nastavení připojení (velikost textu a aplikací ve Windows): automaticky
  podle displeje, nebo pevně 100–300 %. Měřítko platí už na přihlašovací obrazovce Windows.

### Opraveno
- Připojení nastavené rovnou na celou obrazovku mělo na displeji Retina vše drobné (měřítko 100 %).
  Teď dostane stejné měřítko jako okno, a po přepnutí z celé obrazovky do okna se plocha přizpůsobí oknu.
- Připojení na všech monitorech se přizpůsobí, když se během něj monitor připojí, odpojí nebo přesune.
- Celá obrazovka na všech monitorech: Windows dostane každý monitor zvlášť. Dřív dostal jeden obdélník
  přes všechny, takže u monitorů různé velikosti (např. jeden na výšku) byla část plochy mimo obraz.
- Minimalizované okno připojení vrátí kliknutí na ikonu CardGate v Docku nebo přepnutí přes ⌘Tab.
- Po přepnutí z karty na jméno a heslo na přihlašovací obrazovce Windows je předvyplněné jméno
  ve tvaru UPN (jmeno@domena.example.com) z certifikátu na kartě, ne neplatné domena.example.com\jmeno.

## [0.4.2] - 2026-11-11

Srozumitelnější hlášky při konci a selhání připojení, kontrola dostupnosti brány, spolehlivější
zadávání PINu.

### Přidáno
- Přerušené spojení (výpadek sítě, brána) se hlásí jako „Spojení bylo přerušeno“; dřív se okno
  vzdálené plochy jen zavřelo. Vlastní hlášky má i převzetí relace jiným připojením, odpojení
  kvůli nečinnosti a odpojení správcem nebo počítačem; neznámý důvod od Windows se zobrazí jako
  chyba s kódem. Zavření okna, Odpojit a odhlášení ve Windows dál končí bez hlášky.
- Aplikace zkouší, zda je port brány dostupný (při spuštění, změně sítě, přepnutí připojení,
  po neúspěšném připojení a při návratu do aplikace nejvýš jednou za 5 minut), a ještě před
  připojením upozorní na chybějící internet, chybnou adresu nebo firewall. Jde jen o otevření
  a zavření spojení, bránu to nezatěžuje.

### Změněno
- Okno pro PIN zahodí jen znaky napsané v prvních 0,3 s po zobrazení (psaní určené jiné aplikaci)
  a to, co na ně plynule navazuje, dřív 0,7 s – při rychlém psaní se tak ztrácely první číslice
  a mohl odejít neúplný (a tedy chybný) PIN. Enter je dál v prvním okamžiku ignorován.
- Hned po vložení karty do čtečky se zobrazí „Načítám kartu…“; dřív se několik sekund, než
  software ke kartě načetl certifikáty, nedělo nic.

### Opraveno
- Rychle napsaný a hned potvrzený PIN občas ukončil připojování, jako by bylo zrušeno: okno se
  zavíralo ve chvíli, kdy software karty ještě četl počet pokusů, a jeho ovladač spadl. Okno se teď
  ukončí bez čekání na něj.
- Počítač, který vyžaduje jiné zabezpečení připojení (TLS nebo NLA), se hlásí srozumitelně
  a nezaměňuje se s nedostupným počítačem.
- Neexistující nebo nedostupný počítač za bránou (překlep v názvu, vypnutý počítač) se hlásí jako
  „Počítač není dostupný“ s radou zkontrolovat název, místo obecného „Připojení se nezdařilo“.

## [0.4.1] - 2026-11-11

Návod přímo z aplikace a se snímky obrazovky, drobné opravy.

### Přidáno
- Nabídka Nápověda → Návod k CardGate otevře návod na GitHubu v jazyce aplikace.
- Návody (cs, sk, en) obsahují snímky obrazovky.

### Opraveno
- Po změně modulu PKCS#11 v nastavení připojení nebo po přepnutí na jiné připojení se stav karty
  hned přepočítá; dřív mohl do další aktivace aplikace ukazovat „Karta připravena“ podle
  předchozího modulu.
- Okno Klávesové zkratky už nemá zkratku ⌘⇧/, kterou macOS používá pro hledání v nabídce
  Nápověda (nikdy nefungovala); okno je dál v nabídce Nápověda.
- Okno Nastavení zobrazovalo zbytečný posuvník.

### Změněno
- Automatické testy uživatelského rozhraní (bez karty a PINu) běží s každou změnou.

## [0.4.0] - 2026-11-10

Jedna ikona v Docku pro aplikaci i vzdálenou plochu, nastavení aktualizací.

### Přidáno
- Okno **CardGate → Nastavení…** s volbou automatického vyhledávání aktualizací.

### Změněno
- Vzdálená plocha už nemá v Docku vlastní ikonu („exec“) ani název „sdl-freerdp“: v Docku
  a v přepínání ⌘Tab je jen CardGate a kliknutím na něj se vrátíte ke vzdálené ploše. Vždy je
  vidět jedno okno: během připojení vzdálená plocha, po odpojení zase CardGate. Pravé tlačítko
  na ikoně v Docku nabízí Odpojit.
- Okno vzdálené plochy se jmenuje podle připojení („Kancelář – CardGate“).

### Opraveno
- S více připojeními se tlačítka v liště okna schovala do nabídky „»“; přepínač připojení teď
  nahradí název okna a dlouhý název připojení se zkrátí.

## [0.3.0] - 2026-11-10

První veřejná verze: aktualizace jedním kliknutím, oprava přihlášení kartou na Macu s více čtečkami,
dokumentace v češtině.

### Přidáno
- Aktualizace jedním kliknutím (Sparkle): aplikace se při druhém spuštění zeptá, zda hledat nové
  verze automaticky; ručně v menu CardGate → Zkontrolovat aktualizace…. Aktualizace jsou podepsané
  klíčem autora a jiné se nenainstalují.
- Okno O aplikaci odkazuje na zdrojový kód a na možnost podpořit autora (Ko-fi).
- Po delším používání (20 úspěšných připojení, nejdřív za týden) aplikace jednou nenápadně nabídne
  podporu autora; po zavření se už neukáže. Správci ji mohou vypnout (viz návod).

### Opraveno
- Přihlášení kartou ve Windows nefungovalo na Macu s více čtečkami karet (např. se čtečkou
  v klávesnici): do vzdáleného počítače se dostala jen první čtečka. Převod textu ve FreeRDP
  na macOS seznam čteček usekl za prvním názvem.
- Když nejde určit čtečku s kartou, přesměrují se všechny čtečky místo žádné.

### Změněno
- README, změny a poznámky k vydání jsou v češtině (README pro vývojáře v angličtině).

## [0.2.1] - 2026-11-10

Opravy z testování na dalším Macu.

### Opraveno
- Zrušení okna pro PIN (nebo vypršení času) ukončí pokus o připojení; místo něj se už neobjeví
  vlastní okno klienta pro přihlašovací údaje.
- S více čtečkami karet (např. čtečka v klávesnici) chtělo přihlášení do Windows vložit kartu.
  Do vzdáleného počítače se teď přesměruje jen čtečka s kartou.

### Změněno
- Záznam připojení obsahuje operace s přesměrovanou kartou a jejich výsledky (nikdy data posílaná
  kartě) pro řešení potíží s přihlášením.
- Uchovávají se záznamy posledních pěti připojení (`last-session.log`, `last-session.1.log`, …),
  takže neúspěšný pokus jde prohlédnout i po dalším připojení.

## [0.2.0] - 2026-11-10

Zabezpečení po auditu, karty s více certifikáty, rychlejší kontrola karty.

### Zabezpečení
- PIN, který karta odmítla, se jí v rámci stejného připojení už nikdy znovu nenabídne (opětovné
  připojení, změna protokolu) a smaže se z paměti.
- Okno pro PIN v prvním okamžiku po zobrazení ignoruje psaní (určené jiné aplikaci), odešle jen PIN
  délky, kterou karta přijímá, a zobrazí varování karty: dříve zadaný chybný PIN, poslední pokus,
  zablokovaná karta.
- Certifikát brány se před spuštěním klienta ověří systémem macOS (klíčenka, odvolání); přihlášení
  kartou navíc vyžaduje, aby brána uvnitř tunelu předložila stejný certifikát.
- Načítají se jen platně podepsané moduly PKCS#11.
- Soubory ke stažení mají kontrolní součty SHA-256; akce CI jsou připnuté na konkrétní commity.

### Přidáno
- Karty s více certifikáty: prošlé a ještě neplatné certifikáty se ignorují (patch FreeRDP),
  automaticky se použije nejnovější platný přihlašovací certifikát a v nastavení připojení jde
  zvolit konkrétní; okno ukazuje datum konce platnosti a varuje, když certifikát vypršel.
- Upozornění v hlavním okně, když nejnovějšímu přihlašovacímu certifikátu zbývá méně než 14 dní.
- Okno Klávesové zkratky (menu Nápověda) s popisem zkratek vzdálené plochy.
- Adresy IPv6 (v hranatých závorkách) pro počítač i bránu.
- Srozumitelné hlášky, když PIN nebyl zadán včas (okno to po 2 minutách vzdá) nebo má karta více
  přihlašovacích certifikátů; zrušení okna pro PIN jednoduše ukončí pokus.
- Ukončení CardGate při otevřeném připojení se nejdřív zeptá a pak odpojí.

### Změněno
- Kontrola karty trvá asi 2–3 s místo 6 s a neblokuje tlačítko Připojit; kliknutí během kontroly
  na ni počká.

### Opraveno
- Okno pro PIN se zavře, když jeho připojení skončí.
- Připojit je aktivní až po první kontrole nově vložené karty.

## [0.1.0] - 2026-11-09

První verze k testování. Apple Silicon, macOS 15 nebo novější; vyžaduje software ke kartě s modulem
PKCS#11 (např. ProID+). Aplikace není notarizovaná – postup při prvním spuštění je v návodu.

### Přidáno
- Připojení k počítači s Windows přes RD Gateway s přihlášením čipovou kartou (schéma
  `HTTP_EXTENDED_AUTH_SC` klienta Microsoftu), s přesměrováním karty do relace kvůli přihlášení
  do Windows.
- Průvodce prvním spuštěním, nastavení připojení (počítač, brána, okno nebo celá obrazovka,
  počáteční velikost okna, schránka, zvuk, směr posouvání, modul PKCS#11), více připojení a import
  souborů `.rdp`.
- Rozpoznání karty: ukazuje držitele a Připojit povolí jen s použitelnou kartou; vložení a vytažení
  pozná hned a kartu, kterou software ke kartě ztratil (např. po spánku), ohlásí s žádostí o nové
  vložení.
- Vlastní okno pro PIN na monitoru, kde jste klikli na Připojit; PIN se nikdy neukládá, nezapisuje
  do záznamu ani nepředává na příkazové řádce a chybný PIN se nikdy neopakuje.
- Průběžný stav připojení a srozumitelné chybové hlášky s doporučením; okno se záznamem připojení
  a soubor `~/Library/Logs/CardGate/last-session.log` pro podporu.
- Certifikát brány musí být důvěryhodný podle systémových certifikačních autorit.
- Bezpečné klávesové zkratky klienta (levý Control + levý Option + levý Shift), takže psaní nemůže
  odpojit.
- Velikost okna v bodech obrazovky s ostrým vykreslením na Retina; automatická velikost je 80 %
  obrazovky.
- Okno O aplikaci s autorem a licencemi třetích stran.
- Uživatelské rozhraní a návod v angličtině, češtině a slovenštině.
- Samostatná aplikace: FreeRDP 3.33.0 s úpravami CardGate, OpenSSL, SDL, SDL_ttf, FreeType a cJSON
  sestavené z připnutých zdrojů s ověřeným kontrolním součtem.
