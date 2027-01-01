# Distanto – návod

Distanto pripojí váš Mac alebo počítač s Linuxom k vzdialenej ploche pracovného počítača cez bránu
(RD Gateway), ktorá vyžaduje prihlásenie čipovou kartou alebo tokenom.
Tento návod otvoríte aj z aplikácie: **Pomocník → Návod na Distanto**, na Linuxe v hlavnej ponuke (☰) alebo klávesom F1.

## Čo budete potrebovať

- **Mac** s procesorom Apple (M1 a novší), macOS 15 alebo novší, **alebo počítač s Linuxom** (64-bitový procesor
  Intel či AMD) s Ubuntu 24.04 alebo novším, Linux Mint 22, Fedorou 45, alebo RHEL / AlmaLinux / Rocky Linux 10.
  Na Linuxe je Distanto vyskúšané v prostredí GNOME; v KDE Plasma funguje, menej overené je tam zobrazenie na
  zvolenom displeji a klávesové skratky.
- Čipovú kartu s čítačkou alebo USB token.
- Softvér ku karte s modulom PKCS#11 pre váš systém, napr. **ProID+** (pre macOS aj Linux). Na Linuxe Distanto
  použije aj OpenSC, ak vašu kartu pozná.
- Adresu svojho pracovného počítača a brány (dostanete od IT oddelenia, prípadne ako súbor `.rdp`).

## Inštalácia

### Mac

1. Stiahnite `Distanto-X.Y.Z-macOS-arm64.zip` zo stránky Releases a rozbaľte ho (dvojklik).
2. Presuňte **Distanto** do priečinka **Aplikácie**.
3. Pri prvom spustení macOS aplikáciu zablokuje, pretože nie je notarizovaná u Apple.
   Kliknite na **Hotovo**, otvorte **Nastavenia systému → Súkromie a bezpečnosť**, posuňte sa nadol
   k hláseniu o aplikácii Distanto a kliknite na **Aj tak otvoriť**. Potvrďte heslom a znova **Otvoriť**.
   Tento krok je potrebný len raz.

### Linux

1. Zo stránky Releases stiahnite balík pre svoj systém: `distanto_X.Y.Z_amd64.deb` (Ubuntu, Linux Mint)
   alebo `distanto-X.Y.Z-1.x86_64.rpm` (Fedora, RHEL, AlmaLinux, Rocky Linux).
2. V termináli v priečinku so stiahnutým súborom ho nainštalujte:

   ```sh
   sudo apt install ./distanto_X.Y.Z_amd64.deb       # Ubuntu, Linux Mint
   sudo dnf install ./distanto-X.Y.Z-1.x86_64.rpm    # Fedora, RHEL, AlmaLinux, Rocky Linux
   ```

   Spolu s Distantom sa nainštaluje aj služba pre čítačky kariet (pcscd).
3. Nainštalujte softvér ku karte pre Linux (od vydavateľa karty alebo od IT oddelenia).
4. Distanto spustíte z ponuky aplikácií. Súbor `.rdp` otvoríte v správcovi súborov cez
   **Otvoriť v aplikácii → Distanto**.

Balík pridá do systému repozitár Distanta, takže nové verzie prichádzajú s aktualizáciami systému
(pozri [Aktualizácie](#aktualizácie)). Repozitár je podpísaný kľúčom projektu s odtlačkom
`5F63 9D07 057C 0578 B297 7BA3 69A8 0465 D32B 304C`; na Fedore a RHEL sa naň `dnf` pri prvej aktualizácii opýta.

<img src="images/sk/linux-main-window.png" width="560" alt="Distanto na Linuxe (GNOME)">

## Nastavenie pripojenia

1. Spustite Distanto a kliknite na **Nastaviť pripojenie**
   (alebo **Importovať súbor .rdp…**, ak vám ho IT oddelenie poslalo). Pripájajte sa len k adresám
   od IT oddelenia: počas pripojenia môže vzdialený počítač používať vašu kartu.
2. Vyplňte **Počítač** (napr. `pc01.example.com`) a **Bránu**.
3. Voliteľne zvoľte zobrazenie (predvolená je celá obrazovka, alebo okno), pri celej obrazovke s viacerými
   displejmi aj displej (**Hlavný displej** = hlavný displej systému, na Macu ten s lištou menu; keď zvolený displej nie je pripojený, otvorí sa
   na hlavnom), počiatočnú veľkosť okna (**Automaticky** = 80 % obrazovky), mierku (veľkosť textu a aplikácií vo
   Windows; **Automaticky** = mierka, ktorú pre displej nastavuje systém, napr. 200 % na displeji Retina), schránku, zvuk a smer posúvania myšou.
   Kliknite na **Uložiť**.

Pripojení môžete mať aj viac: sú v zozname vľavo. Každé upravíte tlačidlom vedľa jeho názvu, nové
pridáte tlačidlom **Nové pripojenie…** pod zoznamom. Kliknutím pravým tlačidlom na pripojenie otvoríte ponuku,
v ktorej ho môžete aj duplikovať alebo vymazať. Kópia sa otvorí na úpravu a uložiť sa dá, až keď sa od ostatných
pripojení líši ešte niečím okrem názvu.

Menej používané voľby sú v časti **Pokročilé** (otvorí sa kliknutím; certifikát karty, zabezpečenie,
prihlásenie do Windows a modul karty). **Zabezpečenie** nechajte na **Automaticky**: Distanto použije
najsilnejšie zabezpečenie, ktoré počítač prijme (NLA, TLS, alebo Zabezpečenie RDP), zapamätá si ho a
približne po mesiaci skúsi, či počítač neprijme silnejšie. V zátvorke je vidieť, čo sa práve používa, napr.
**Automaticky (NLA)**. NLA, TLS alebo Zabezpečenie RDP voľte len na pokyn IT oddelenia.

**Prihlásenie do Windows**: predvolené **Kartou** prihlási do Windows kartou (s NLA bez ďalšieho PINu). Ak
Windows na počítači prihlásenie kartou neprijme (napr. pred prihlasovacou obrazovkou ukáže chybu), zvoľte
**Menom a heslom**: k bráne vás karta prihlási ďalej, Windows však ukáže svoju prihlasovaciu obrazovku a
opýta sa na heslo. Ak Windows ponúkne PIN karty, zvoľte **Možnosti prihlásenia** a heslo; nabudúce zvyčajne
ponúkne rovno heslo. Karta zostane vo Windows k dispozícii (napr. na podpisy).

<img src="images/sk/welcome.png" width="560" alt="Uvítacia obrazovka Distanto">
<img src="images/sk/connection-settings.png" width="560" alt="Nastavenie pripojenia">

## Pripojenie

1. Vložte kartu alebo token.
2. Kliknite na **Pripojiť**. Kým sa plocha neotvorí, môžete pokus ukončiť tlačidlom **Zrušiť**.
3. Zadajte **PIN** ku karte. Pozor: po niekoľkých chybných pokusoch sa karta zablokuje.
   S NLA vás tento PIN prihlási aj do Windows. Bez NLA si Windows na prihlasovacej obrazovke vypýta PIN
   ešte raz (ak ponúkne heslo, zvoľte prihlásenie čipovou kartou).
4. Otvorí sa okno so vzdialenou plochou.
   - **Mac:** okno Distanto sa skryje. V Docku je stále len ikona Distanto: kliknutím na ňu (alebo cez ⌘Tab)
     sa vrátite k vzdialenej ploche. Zelené tlačidlo v záhlaví okna prepína celú obrazovku. Pravým tlačidlom
     na ikone v Docku zvolíte **Odpojiť**. Vpravo v záhlaví je mierka vzdialenej plochy (napr. 150 %):
     lupami ju zmenšíte alebo zväčšíte, kliknutím na číslo vyberiete zo zoznamu (aj mierku pri pripojení).
     Tlačidlo vedľa otvorí log pripojenia. Na celej obrazovke sa záhlavie ukáže po prejdení myšou k hornému okraju.
   - **Linux:** okno Distanto zostáva otvorené (s tlačidlom **Odpojiť**), v paneli je jedna ikona Distanto.
     Zatvorením okna Distanto pripojenie ukončíte; Distanto sa predtým opýta.
     Hore vo vzdialenej ploche je lišta pripojenia: ukáže sa po prejdení myšou k hornému okraju (po prechode
     na celú obrazovku na chvíľu sama) a špendlíkom ju necháte zobrazenú. Je na nej mierka vzdialenej plochy
     (⊖, percentá so zoznamom, ⊕), log pripojenia, prepnutie medzi oknom a celou obrazovkou, minimalizácia
     a **Odpojiť**.

   Windows zmení veľkosť textu a aplikácií hneď, bez odpojenia; pri ďalšom pripojení platí opäť mierka
   z nastavenia pripojenia.
5. Na Macu sa po odpojení alebo zatvorení vzdialenej plochy okno Distanto znova zobrazí. Keď máte otvorených plôch
   viac, ukáže sa namiesto neho tá, ktorú ste používali predtým.

**Viac počítačov naraz:** ďalšie pripojenie spustíte rovnako ako prvé. Tlačidlo **Zobraziť Distanto** v záhlaví
vzdialenej plochy (na Linuxe v lište pripojenia) vás vráti do okna Distanto, kde vyberiete iné pripojenie a kliknete na
**Pripojiť** (alebo naň v zozname dvakrát kliknete).
- Karta prihlasuje pripojenia jedno po druhom: ďalšie čaká vo fronte, kým predchádzajúce kartu používa, a potom
  pokračuje samo. Windows z karty čítajú aj po otvorení plochy, takže to môže trvať minútu až dve. PIN zadáte pre každé pripojenie zvlášť; okno PINu ukazuje, pre ktoré je.
- Medzi plochami prepínate tlačidlami s názvami pripojení v záhlaví vzdialenej plochy (na Linuxe v lište pripojenia).
  Keď je plôch viac než tri alebo je okno úzke, je tam namiesto nich jedno tlačidlo so zoznamom. Na ďalšiu plochu
  prejdete aj klávesovou skratkou.
- V zozname pripojení je pri každom ikona jeho stavu, po prejdení myšou sa ukáže aj slovami. Dvojitým kliknutím na
  pripojené, alebo tlačidlom **Zobraziť plochu**, otvoríte jeho plochu.
- Na Macu vás ikona v Docku a ⌘Tab vráti na plochu, ktorú ste používali naposledy. Po kliknutí pravým tlačidlom na
  ikonu vyberiete ktorúkoľvek z nich, okno Distanto alebo odpojenie.
- K rovnakému počítaču sa dvakrát pripojiť nedá, Windows by prvú reláciu odovzdali druhému pripojeniu.

**Schránka** (keď je v nastavení pripojenia zapnutá): text a obrázky skopírujete medzi počítačom a Windows oboma smermi.
Súbory na Macu tiež oboma smermi – súbor skopírovaný vo Finderi vložíte v Prieskumníkovi Windows a naopak. Na Linuxe
zatiaľ len do Windows (skopírovať v správcovi súborov, vložiť v Prieskumníkovi); z Windows do Linuxu súbory zatiaľ nejdú.

V **Distanto → Nastavenia…** (⌘,), na Linuxe v hlavnej ponuke (☰) → **Nastavenia…** (Ctrl+,), sú tri voľby,
všetky predvolene zapnuté:
- **Udržiavať pripojenie a po výpadku ho obnoviť** – pri krátkom výpadku siete sa Distanto pripojí
  znova samo, bez nového PINu. Plocha medzitým ukazuje posledný obraz a nereaguje. Na Macu je nad ňou
  okienko „Pripojenie sa prerušilo. Obnovujem…“ s tlačidlom Odpojiť, na Linuxe túto správu ukazuje
  hlavné okno Distanta. Po 2,5–5 minútach to vzdá. Karta musí byť
  v čítačke: bez nej sa obnova nepodarí (Distanto ukáže, že na karte nenašiel certifikát).
- **Počas pripojenia nenechať Mac uspať** (na Linuxe **počítač**) – počítač sa pri nečinnosti neuspí
  a pripojenie vydrží; displej môže zhasnúť podľa nastavení systému. Zatvorenie veka alebo ručné uspanie
  počítač uspí aj tak.
- **Pýtať sa pred odpojením** – zatvorenie okna vzdialenej plochy (na Macu aj ⌘Q v ňom) sa najprv opýta.
  **Odpojiť** v Distanto, v Docku alebo v lište pripojenia sa nepýta.

<img src="images/sk/main-window.png" width="560" alt="Hlavné okno s pripravenou kartou">
<img src="images/sk/pin.png" width="290" alt="Okno na zadanie PINu">

Klávesové skratky klienta (celá obrazovka, odpojenie…) sa používajú s klávesmi **ľavý Control + ľavý Option +
ľavý Shift** (na Linuxe **Ctrl + Alt + Shift**) a písmenom (napr. **Enter** = celá obrazovka). **+** a **−**
zväčší či zmenší mierku vzdialenej plochy o krok, **0** vráti mierku z nastavení pripojenia (aj na numerickej
klávesnici). **N** prejde na ďalšiu vzdialenú plochu, **H** ukáže okno Distanto. Všetky ukáže tlačidlo s klávesnicou v záhlaví okna Distanto.

## Aktualizácie

### Mac

Distanto hľadá nové verzie automaticky raz denne; vypnúť to ide v **Distanto → Nastavenia…** (⌘,).
Ručne: menu **Distanto → Skontrolovať aktualizácie…**. Nová verzia sa nainštaluje jedným kliknutím;
aplikácia prijme len aktualizáciu podpísanú kľúčom autora. Kontrola len stiahne zoznam verzií
z GitHubu a nič o vás neodosiela.

<img src="images/sk/settings.png" width="420" alt="Nastavenia aplikácie">

### Linux

Nové verzie prichádzajú s aktualizáciami systému (Aktualizácia softvéru, alebo `sudo apt update && sudo apt
upgrade`, `sudo dnf upgrade`) z repozitára Distanta. Ten obsahuje len najnovšiu verziu; staršie sú na stiahnutie
na stránke Releases. Distanto sa raz denne pozrie na GitHub, či vyšla nová verzia, a raz na ňu upozorní
(nič o vás neodosiela); vypnúť to ide v **Nastaveniach**.

Odinštalovanie:

```sh
sudo apt remove distanto     # Ubuntu, Linux Mint: repozitár zostane nastavený
sudo apt purge distanto      # … aj s repozitárom a jeho kľúčom
sudo dnf remove distanto     # Fedora, RHEL: aj s repozitárom
```

Vaše pripojenia a nastavenia zostanú v priečinkoch `~/.config/distanto`, `~/.local/state/distanto`
a v súbore `~/.config/io.github.jk_sw.Distanto.plist`; zmažte ich, ak ich už nepotrebujete.

## Bezpečnosť

- PIN sa nikde neukladá. Dialóg na PIN prijme len PIN v dĺžke, akú karta povoľuje, a upozorní,
  keď už bol skôr zadaný chybný PIN alebo ide o posledný pokus. Počas pripojenia zostáva PIN len
  v pamäti klienta (na prihlásenie do Windows a obnovenie po výpadku); PIN, ktorý karta odmietne,
  sa už nikdy znova nepoužije. Ani iná otvorená plocha prihlásená
  rovnakou kartou jej potom skôr zadaný PIN nepošle.
- Počas pripojenia je karta sprístupnená vzdialenému počítaču (kvôli prihláseniu do Windows).
  Programy vo vzdialenej relácii ju môžu používať rovnako, ako keby bola vložená priamo v ňom.
  Po skončení práce sa odpojte, prípadne kartu vytiahnite.
- Aplikácia sa pripojí len k bráne s dôveryhodným certifikátom. Ak ohlási nedôveryhodný
  certifikát, nepokračujte a kontaktujte IT oddelenie.
- Na Macu musí certifikát brány vydať verejne dôveryhodná certifikačná autorita. Certifikát internej
  (firemnej) autority aplikácia neprijme, aj keď mu Mac dôveruje (napr. v Kľúčenke alebo cez
  správu zariadení) – ohlási, že certifikát brány nie je verejne dôveryhodný.
- Spojenie medzi bránou a počítačom je pri NLA a TLS šifrované protokolom TLS. Zabezpečenie RDP používa
  staršiu šifru RC4; automatika ho použije len pri počítači, ktorý nič iné neprijme. S NLA navyše
  počítač overí vašu kartu ešte pred zobrazením prihlasovacej obrazovky.
- Certifikát počítača si Distanto zapamätá pri prvom pripojení. Keď sa neskôr zmení, pripojenie
  zastaví (**Certifikát počítača sa zmenil**). Tlačidlom **Dôverovať novému certifikátu** ho prijmite,
  len keď správca počítača potvrdí, že bol obnovený, a jeho odtlačok SHA-256 súhlasí s odtlačkom v hlásení.
  S NLA prijme Distanto obnovený certifikát samo: počítač pri prihlásení kartou (Kerberos) preukáže, že je
  to stále on, ešte predtým, ako mu Distanto pošle vaše prihlasovacie údaje.
- Automatické zabezpečenie nikdy potichu neprejde na slabšie. Keď počítač predtým prijímal TLS alebo NLA
  a teraz ponúka len slabšie zabezpečenie, Distanto sa nepripojí, kým nekliknete na **Pripojiť sa
  slabším zabezpečením**; bez potvrdenia správcu to nerobte.

## Keď niečo nefunguje

| Hlásenie | Čo robiť |
|---|---|
| Na karte sa nenašiel certifikát | Vytiahnite kartu/token, znova zasuňte a skúste znova. |
| Karta teraz nie je dostupná na prihlásenie | Karta neodpovedá, napr. po prebudení počítača. Na Macu ju Distanto najprv skúsi samo obnoviť; keď sa hlásenie aj tak zobrazí, kartu/token vytiahnite a znova zasuňte. |
| Softvér pre čipovú kartu sa nenašiel | Nainštalujte softvér určený pre vašu kartu – poradí vám s ním IT oddelenie. |
| Vloženú kartu nemožno prečítať | Karta je v čítačke, ale nainštalovaný softvér ju nepozná (napr. všeobecný OpenSC namiesto softvéru od vydavateľa karty), alebo ide o inú kartu. Ak je to vaša prihlasovacia karta, nainštalujte softvér určený pre ňu, prípadne kartu vytiahnite a znova zasuňte. |
| Chybný PIN | Zadajte správny PIN – opakované chyby kartu zablokujú. |
| Karta prihlásenie odmietla | PIN mohol byť chybný, alebo zlyhala karta či čítačka. Vytiahnite kartu, vložte ju znova a pripojte sa. Opakované chybné PINy kartu zablokujú. |
| Karta je zablokovaná | Chybný PIN bol zadaný príliš veľakrát. Odblokujte kartu kódom PUK alebo kontaktujte IT oddelenie. |
| PIN treba zadať znova | Od pripojenia bol pri karte použitý chybný PIN, alebo bol PIN zmenený. Distanto preto skôr zadaný PIN znova nepoužilo, aby sa karta nezablokovala. Pripojte sa znova a zadajte platný PIN. |
| Kartu práve používa iné pripojenie alebo program | Počkajte, pripájanie bude samo pokračovať, hneď ako bude karta voľná. Ak to trvá dlho, zatvorte programy, ktoré kartu používajú. |
| Typ kľúča na karte nie je podporovaný | K bráne sa dá prihlásiť len kartou s kľúčom RSA. Kontaktujte IT oddelenie. |
| Bránu nie je možné kontaktovať | Skontrolujte pripojenie k internetu a adresu brány. |
| Pripojenie nemá zadanú bránu | Distanto sa pripája len cez bránu. Kliknite na **Upraviť pripojenie** a doplňte adresu brány. |
| Spojenie bolo prerušené | Sieť vypadla a obnovenie sa nepodarilo (alebo je v Nastaveniach vypnuté). Skontrolujte pripojenie k internetu a pripojte sa znova. |
| Modul čipovej karty nie je od overeného vydavateľa | Modul ku karte nepochádza od overeného výrobcu. Použite ho (**Použiť tento modul…**), len ak viete, odkiaľ je (napr. od IT oddelenia). |
| Modul čipovej karty nastavený pre toto pripojenie sa nenašiel | Opravte cestu v **Upraviť pripojenie** (časť Pokročilé), alebo ju nechajte prázdnu. |
| Počítač vyžaduje silnejšie zabezpečenie pripojenia | V nastaveniach pripojenia zvoľte **Zabezpečenie: Automaticky**. Ak už je zvolené, počítač vyžaduje NLA, ktoré sa nepodarilo použiť – postupujte podľa hlásenia, prípadne kontaktujte IT oddelenie. |
| Počítač ponúka len slabšie zabezpečenie pripojenia | Ak to správca počítača zmenil zámerne, kliknite na **Pripojiť sa slabším zabezpečením**. Inak sa nepripájajte a kontaktujte IT oddelenie. |
| Certifikát počítača sa zmenil | Novému certifikátu dôverujte, len keď správca potvrdí jeho obnovenie a odtlačok (pozri Bezpečnosť). |
| Váš účet sa k tomuto počítaču nesmie pripojiť | Požiadajte správcu počítača o pridanie do skupiny Používatelia vzdialenej pracovnej plochy. |
| Čas na Macu (na tomto počítači) sa líši od času v doméne | Skontrolujte dátum a čas (na Macu Nastavenia systému → Všeobecné → Dátum a čas, na Linuxe nastavenie dátumu a času v systéme) a pripojte sa znova. |
| Doména tento počítač nepozná | V nastaveniach pripojenia zadajte celé meno počítača s doménou (napr. `pc01.example.com`). |
| Brána nepovoľuje pripojenie k tomuto počítaču | Skontrolujte celé meno počítača; ak je správne, kontaktujte IT oddelenie. |
| Brána je dočasne nedostupná | Brána je preťažená alebo v údržbe. Skúste to o chvíľu znova. |
| Váš účet je zakázaný / zablokovaný, Platnosť vášho účtu skončila | Kontaktujte IT oddelenie. |
| Počítač nemá licenciu pre vzdialenú plochu | Kontaktujte IT oddelenie. |
| Program vzdialenej plochy neočakávane skončil | Pripojte sa znova. Ak sa to opakuje, nahláste chybu v Issues a priložte archív z **Uložiť log…** (pozri nižšie). |
| Windows pri prihlásení kartou ukáže chybu (napr. „Hash generation … is not enabled on the server“) | Windows na tomto počítači prihlásenie kartou neprijíma. V nastaveniach pripojenia zvoľte **Prihlásenie do Windows: Menom a heslom**. |
| Prihlásenie k počítaču kartou sa nepodarilo | Pripojte sa znova, Distanto sa potom pripojí bez NLA. Ak počítač NLA vyžaduje, kontaktujte IT oddelenie (brána potrebuje KDC proxy). |
| Pri tomto pripojení nemožno použiť NLA | Zadajte celé meno počítača s doménou (napr. `pc01.example.com`) a skontrolujte pripojenie k internetu, prípadne k sieti organizácie (kvôli stiahnutiu certifikačnej autority karty). |
| Linux: Distanto nevidí čítačku ani kartu | Skontrolujte, že beží služba čítačiek kariet: `systemctl status pcscd.socket` (prípadne `sudo systemctl enable --now pcscd.socket`), a čítačku pripojte znova. |

Podrobnosti nájdete v logu pripojenia: otvorí ho tlačidlo s dokumentom v záhlaví okna Distanto (na Macu aj
menu **Okno → Log pripojenia**). Okno ukazuje log pripojenia, ktoré je vybrané v zozname. V predvolenom zobrazení **Dôležité** ukazuje
zrozumiteľne priebeh pripojenia: upozornenia oranžovo (napr. slabšie zabezpečenie RDP, výpadok
siete alebo vybratie karty z čítačky), chyby červeno. V zobrazení **Podrobnosti** uvidíte všetky
riadky logu; známe neškodné správy sú sivé. Tlačidlo **Kopírovať log** skopíruje to, čo okno práve
ukazuje (dôležité správy, alebo celý log). **Uložiť log…** uloží archív ZIP s tromi súbormi – dôležité
správy (`important.txt`), celý log so všetkými podrobnosťami (`connection.log`) a anonymné diagnostické
údaje (`diagnostics.txt`: verzia aplikácie a systému, model počítača, displeje, softvér a typ karty, nastavenia
pripojenia bez adries) – aby ste ho mohli poslať IT oddeleniu. Mená počítača a brány, názov pripojenia
a účet Windows sú v archíve nahradené `***`, takže ho môžete poslať bez úprav. Log nikdy neobsahuje PIN.
Logy posledných desiatich pripojení sú aj v priečinku `~/Library/Logs/Distanto` (na Linuxe
`~/.local/state/distanto/logs`).

Chybu aplikácie alebo námet nahláste v [Issues](https://github.com/JK-SW/Distanto/issues) a priložte archív
z **Uložiť log…** (skopírovaný log mená počítača a brány obsahuje). Bezpečnostný problém hláste neverejne
([Report a vulnerability](https://github.com/JK-SW/Distanto/security/advisories/new)).

## Pre správcov IT

Po dlhšom používaní (20 úspešných pripojení, najskôr po týždni) aplikácia raz nenápadne ponúkne
podporu autora; po zatvorení sa už nikdy neukáže. Ponuku možno na Macu plošne vypnúť:

```sh
defaults write io.github.jk-sw.distanto DonationPromptDisabled -bool true
```

(alebo konfiguračným profilom pre doménu `io.github.jk-sw.distanto`). Na Linuxe ukončite Distanto a v súbore
`~/.config/io.github.jk_sw.Distanto.plist` daného používateľa doplňte dovnútra `<dict>` riadky
`<key>DonationPromptDisabled</key>` a `<true/>`.

**Zabezpečenie pripojenia k počítaču.** Distanto podporuje NLA, TLS aj Zabezpečenie RDP; automatika použije
najsilnejšie, ktoré počítač prijme. Odporúčame NLA (jeden PIN, počítač overí kartu pred prihlásením).
NLA s kartou potrebuje:
- na bráne RD Gateway zverejnenú službu KDC proxy (`https://<brána>/KdcProxy`), cez ktorú Distanto
  overí kartu u radiča domény (Kerberos PKINIT),
- meno počítača v DNS doméne Active Directory: realm je prípona mena veľkými písmenami
  (`pc01.example.com` → `EXAMPLE.COM`); pri počítači v inej DNS zóne NLA zlyhá a Distanto sa pripojí bez neho,
- certifikáty radičov domény vydané pod rovnakou koreňovou certifikačnou autoritou ako certifikáty kariet
  (Distanto ju stiahne podľa adries v certifikáte karty a uloží),
- používateľa s oprávnením prihlásiť sa cez Vzdialenú pracovnú plochu,
- čas na Macu či počítači s Linuxom zhodný s časom v doméne (Kerberos; inak Distanto ohlási rozdiel času
  a pripojí sa bez NLA).

Na počítači sa zabezpečenie nastavuje politikami skupiny v **Konfigurácia počítača → Šablóny na správu →
Súčasti systému Windows → Služby vzdialenej pracovnej plochy → Hostiteľ relácie vzdialenej pracovnej plochy →
Zabezpečenie**: „Require use of specific security layer for remote (RDP) connections“ = **SSL** a „Require
user authentication for remote connections by using Network Level Authentication“ = **Povolené**.

**Linux:** balíky sa inštalujú z repozitára `https://jk-sw.github.io/Distanto/deb` (APT, `stable main`) a
`https://jk-sw.github.io/Distanto/rpm` (DNF), ktoré balík nastaví sám (`/etc/apt/sources.list.d/distanto.sources`,
`/etc/yum.repos.d/distanto.repo`). Verejný kľúč repozitára je v repozitári projektu
(`app/linux-repository-key.asc`, odtlačok vyššie).
