# Distanto – návod

Distanto připojí váš Mac nebo počítač s Linuxem ke vzdálené ploše pracovního počítače přes bránu
(RD Gateway), která vyžaduje přihlášení čipovou kartou nebo tokenem.
Tento návod otevřete i z aplikace: **Nápověda → Návod k Distanto**, na Linuxu v hlavní nabídce (☰) nebo klávesou F1.

## Co budete potřebovat

- **Mac** s procesorem Apple (M1 a novější), macOS 15 nebo novější, **nebo počítač s Linuxem** (64bitový procesor
  Intel či AMD) s Ubuntu 24.04 nebo novějším, Linux Mint 22, Fedorou 45, nebo RHEL / AlmaLinux / Rocky Linux 10.
  Na Linuxu je Distanto vyzkoušené v prostředí GNOME; v KDE Plasma funguje, méně ověřené je tam zobrazení na
  zvoleném displeji a klávesové zkratky.
- Čipovou kartu se čtečkou nebo USB token.
- Software ke kartě s modulem PKCS#11 pro váš systém, např. **ProID+** (pro macOS i Linux). Na Linuxu Distanto
  použije i OpenSC, pokud vaši kartu zná.
- Adresu svého pracovního počítače a brány (dostanete od IT oddělení, případně jako soubor `.rdp`).

## Instalace

### Mac

1. Stáhněte `Distanto-X.Y.Z-macOS-arm64.zip` ze stránky Releases a rozbalte ho (dvojklik).
2. Přetáhněte **Distanto** do složky **Aplikace**.
3. Při prvním spuštění macOS aplikaci zablokuje, protože není notarizovaná u Applu.
   Klikněte na **Hotovo**, otevřete **Nastavení systému → Soukromí a zabezpečení**, sjeďte dolů
   k hlášce o aplikaci Distanto a klikněte na **Přesto otevřít**. Potvrďte heslem a znovu **Otevřít**.
   Tento krok je potřeba jen jednou.

### Linux

1. Ze stránky Releases stáhněte balíček pro svůj systém: `distanto_X.Y.Z_amd64.deb` (Ubuntu, Linux Mint)
   nebo `distanto-X.Y.Z-1.x86_64.rpm` (Fedora, RHEL, AlmaLinux, Rocky Linux).
2. V terminálu ve složce se staženým souborem ho nainstalujte:

   ```sh
   sudo apt install ./distanto_X.Y.Z_amd64.deb       # Ubuntu, Linux Mint
   sudo dnf install ./distanto-X.Y.Z-1.x86_64.rpm    # Fedora, RHEL, AlmaLinux, Rocky Linux
   ```

   Spolu s Distantem se nainstaluje i služba pro čtečky karet (pcscd).
3. Nainstalujte software ke kartě pro Linux (od vydavatele karty nebo od IT oddělení).
4. Distanto spustíte z nabídky aplikací. Soubor `.rdp` otevřete ve správci souborů přes
   **Otevřít v aplikaci → Distanto**.

Balíček přidá do systému repozitář Distanta, takže nové verze přicházejí s aktualizacemi systému
(viz [Aktualizace](#aktualizace)). Repozitář je podepsaný klíčem projektu s otiskem
`5F63 9D07 057C 0578 B297 7BA3 69A8 0465 D32B 304C`; na Fedoře a RHEL se na něj `dnf` při první aktualizaci zeptá.

<img src="images/cs/linux-main-window.png" width="560" alt="Distanto na Linuxu (GNOME)">

## Nastavení připojení

1. Spusťte Distanto a klikněte na **Nastavit připojení**
   (nebo **Importovat soubor .rdp…**, pokud vám ho IT oddělení poslalo). Připojujte se jen k adresám
   od IT oddělení: po dobu připojení může vzdálený počítač používat vaši kartu.
2. Vyplňte **Počítač** (např. `pc01.example.com`) a **Bránu**.
3. Volitelně zvolte zobrazení (výchozí je celá obrazovka, nebo okno), u celé obrazovky s více displeji také
   displej (**Hlavní displej** = hlavní displej systému, na Macu ten s řádkem nabídek; když zvolený displej není připojený, otevře se na
   hlavním), počáteční velikost okna
   (**Automaticky** = 80 % obrazovky), měřítko (velikost textu a aplikací ve Windows; **Automaticky** = měřítko,
   které pro displej nastavuje systém, např. 200 % na displeji Retina), schránku, zvuk a směr posouvání myší. Klikněte na **Uložit**.

Připojení můžete mít i více: jsou v seznamu vlevo. Každé upravíte tlačítkem vedle jeho názvu, nové
přidáte tlačítkem **Nové připojení…** pod seznamem. Kliknutím pravým tlačítkem na připojení otevřete nabídku,
ve které ho můžete také duplikovat nebo smazat. Kopie se otevře k úpravě a uložit jde, až se od ostatních
připojení liší ještě něčím kromě názvu.

Méně používané volby jsou v části **Pokročilé** (otevře se kliknutím; certifikát karty, zabezpečení,
přihlášení do Windows a modul karty). **Zabezpečení** nechte na **Automaticky**: Distanto použije
nejsilnější zabezpečení, které počítač přijme (NLA, TLS, nebo Zabezpečení RDP), zapamatuje si ho a zhruba po
měsíci zkusí, zda počítač nepřijme silnější. V závorce je vidět, co se právě používá, např. **Automaticky
(NLA)**. NLA, TLS nebo Zabezpečení RDP volte jen na pokyn IT oddělení.

**Přihlášení do Windows**: výchozí **Kartou** přihlásí do Windows kartou (s NLA bez dalšího PINu). Pokud
Windows na počítači přihlášení kartou nepřijme (např. před přihlašovací obrazovkou ukáže chybu), zvolte
**Jménem a heslem**: k bráně vás karta přihlásí dál, Windows ale ukáže svou přihlašovací obrazovku a zeptá
se na heslo. Pokud Windows nabídne PIN karty, zvolte **Možnosti přihlášení** a heslo; příště obvykle nabídne
rovnou heslo. Karta zůstane ve Windows k dispozici (např. pro podpisy).

<img src="images/cs/welcome.png" width="560" alt="Uvítací obrazovka Distanto">
<img src="images/cs/connection-settings.png" width="560" alt="Nastavení připojení">

## Připojení

1. Vložte kartu nebo token.
2. Klikněte na **Připojit**. Dokud se plocha neotevře, můžete pokus ukončit tlačítkem **Zrušit**.
3. Zadejte **PIN** ke kartě. Pozor: po několika chybných pokusech se karta zablokuje.
   S NLA vás tento PIN přihlásí i do Windows. Bez NLA si Windows na přihlašovací obrazovce řekne o PIN
   ještě jednou (pokud nabídne heslo, zvolte přihlášení čipovou kartou).
4. Otevře se okno se vzdálenou plochou.
   - **Mac:** okno Distanto se schová. V Docku je stále jen ikona Distanto: kliknutím na ni (nebo přes ⌘Tab)
     se vrátíte ke vzdálené ploše. Zelené tlačítko v záhlaví okna přepíná celou obrazovku. Pravým tlačítkem
     na ikoně v Docku zvolíte **Odpojit**. Vpravo v záhlaví je měřítko vzdálené plochy (např. 150 %):
     lupami ho zmenšíte nebo zvětšíte, kliknutím na číslo vyberete ze seznamu (i měřítko při připojení).
     Tlačítko vedle otevře log připojení. Na celé obrazovce se záhlaví ukáže po najetí myší k hornímu okraji.
   - **Linux:** okno Distanto zůstává otevřené (s tlačítkem **Odpojit**), v panelu je jedna ikona Distanto.
     Zavřením okna Distanto připojení ukončíte; Distanto se předtím zeptá.
     Nahoře ve vzdálené ploše je lišta připojení: ukáže se po najetí myší k hornímu okraji (po přechodu na
     celou obrazovku na chvíli sama) a špendlíkem ji necháte zobrazenou. Je na ní měřítko vzdálené plochy
     (⊖, procenta se seznamem, ⊕), log připojení, přepnutí mezi oknem a celou obrazovkou, minimalizace a
     **Odpojit**.

   Windows změní velikost textu a aplikací hned, bez odpojení; při dalším připojení platí zase měřítko
   z nastavení připojení.
5. Na Macu se po odpojení nebo zavření vzdálené plochy okno Distanto zase zobrazí. Když máte otevřených ploch
   víc, ukáže se místo něj ta, kterou jste používali předtím.

**Více počítačů najednou:** další připojení spustíte stejně jako první. Tlačítko **Zobrazit Distanto** v záhlaví
vzdálené plochy (na Linuxu v liště připojení) vás vrátí do okna Distanto, kde vyberete jiné připojení a kliknete na
**Připojit** (nebo na něj v seznamu poklepete).
- Karta přihlašuje připojení jedno po druhém: další čeká ve frontě, dokud předchozí kartu používá, a pak pokračuje samo.
  Windows si z karty čtou i po otevření plochy, takže to může trvat minutu až dvě.
  PIN zadáte pro každé připojení zvlášť; okno PINu ukazuje, pro které je.
- Mezi plochami přepínáte tlačítky s názvy připojení v záhlaví vzdálené plochy (na Linuxu v liště připojení). Když
  je ploch víc než tři nebo je okno úzké, je tam místo nich jedno tlačítko se seznamem. Na další plochu přejdete i
  klávesovou zkratkou.
- V seznamu připojení je u každého ikona jeho stavu, po najetí myší se ukáže i slovy. Poklepáním na připojené, nebo
  tlačítkem **Zobrazit plochu**, otevřete jeho plochu.
- Na Macu vás ikona v Docku a ⌘Tab vrátí na plochu, kterou jste používali naposledy. Po kliknutí pravým tlačítkem na
  ikonu vyberete kteroukoli z nich, okno Distanto nebo odpojení.
- Ke stejnému počítači se dvakrát připojit nejde, Windows by první relaci předaly druhému připojení.

**Schránka** (když je v nastavení připojení zapnutá): text a obrázky zkopírujete mezi počítačem a Windows oběma směry.
Soubory na Macu také oběma směry – soubor zkopírovaný ve Finderu vložíte v Průzkumníku Windows a naopak. Na Linuxu
zatím jen do Windows (zkopírovat ve správci souborů, vložit v Průzkumníku); z Windows do Linuxu soubory zatím nejdou.

V **Distanto → Nastavení…** (⌘,), na Linuxu v hlavní nabídce (☰) → **Nastavení…** (Ctrl+,), jsou tři volby,
všechny výchozí zapnuté:
- **Udržovat připojení a po výpadku ho obnovit** – při krátkém výpadku sítě se Distanto připojí
  znovu samo, bez nového PINu. Plocha mezitím ukazuje poslední obraz a nereaguje. Na Macu je nad ní
  okénko „Připojení se přerušilo. Obnovuji…“ s tlačítkem Odpojit, na Linuxu tuto zprávu ukazuje
  hlavní okno Distanta. Po 2,5–5 minutách to vzdá. Karta musí být
  ve čtečce: bez ní se obnova nepovede (Distanto ukáže, že na kartě nenašel certifikát).
- **Během připojení nenechat Mac usnout** (na Linuxu **počítač**) – počítač při nečinnosti neusne a připojení
  vydrží; displej může zhasnout podle nastavení systému. Zavření víka nebo ruční uspání počítač uspí i tak.
- **Ptát se před odpojením** – zavření okna vzdálené plochy (na Macu i ⌘Q v něm) se nejdřív zeptá.
  **Odpojit** v Distanto, v Docku nebo v liště připojení se neptá.

<img src="images/cs/main-window.png" width="560" alt="Hlavní okno s připravenou kartou">
<img src="images/cs/pin.png" width="290" alt="Okno pro zadání PINu">

Klávesové zkratky klienta (celá obrazovka, odpojení…) se používají s klávesami
**levý Control + levý Option + levý Shift** (na Linuxu **Ctrl + Alt + Shift**) a písmenem (např. **Enter** =
celá obrazovka). **+** a **−** zvětší či zmenší měřítko vzdálené plochy o krok, **0** vrátí měřítko z nastavení
připojení (i na numerické klávesnici). **N** přejde na další vzdálenou plochu, **H** ukáže okno Distanto. Všechny ukáže tlačítko s klávesnicí v záhlaví okna Distanto.

## Aktualizace

### Mac

Distanto hledá nové verze automaticky jednou denně; vypnout to jde v **Distanto → Nastavení…** (⌘,).
Ručně: menu **Distanto → Zkontrolovat aktualizace…**. Nová verze se nainstaluje jedním kliknutím;
aplikace přijme jen aktualizaci podepsanou klíčem autora. Kontrola jen stáhne seznam verzí
z GitHubu a nic o vás neodesílá.

<img src="images/cs/settings.png" width="420" alt="Nastavení aplikace">

### Linux

Nové verze přicházejí s aktualizacemi systému (Aktualizace softwaru, nebo `sudo apt update && sudo apt upgrade`,
`sudo dnf upgrade`) z repozitáře Distanta. Ten obsahuje jen nejnovější verzi; starší jsou ke stažení na
stránce Releases. Distanto se jednou denně podívá na GitHub, zda vyšla nová verze, a jednou na ni upozorní
(nic o vás neodesílá); vypnout to jde v **Nastavení**.

Odinstalace:

```sh
sudo apt remove distanto     # Ubuntu, Linux Mint: repozitář zůstane nastavený
sudo apt purge distanto      # … i s repozitářem a jeho klíčem
sudo dnf remove distanto     # Fedora, RHEL: i s repozitářem
```

Vaše připojení a nastavení zůstanou ve složkách `~/.config/distanto`, `~/.local/state/distanto`
a v souboru `~/.config/io.github.jk_sw.Distanto.plist`; smažte je, pokud je už nepotřebujete.

## Bezpečnost

- PIN se nikde neukládá. Dialog pro PIN přijme jen PIN v délce, jakou karta povoluje, a upozorní,
  když už byl dříve zadán chybný PIN nebo jde o poslední pokus. Po dobu připojení zůstává PIN jen
  v paměti klienta (pro přihlášení do Windows a obnovení po výpadku); PIN, který karta odmítne,
  se už nikdy znovu nepoužije. Ani jiná otevřená plocha přihlášená
  stejnou kartou jí pak dříve zadaný PIN nepošle.
- Po dobu připojení je karta zpřístupněna vzdálenému počítači (kvůli přihlášení do Windows).
  Programy ve vzdálené relaci ji mohou používat stejně, jako by byla vložená přímo v něm.
  Po skončení práce se odpojte, případně kartu vytáhněte.
- Aplikace se připojí jen k bráně s důvěryhodným certifikátem. Pokud ohlásí nedůvěryhodný
  certifikát, nepokračujte a kontaktujte IT oddělení.
- Na Macu musí certifikát brány vydat veřejně důvěryhodná certifikační autorita. Certifikát vnitřní
  (firemní) autority aplikace nepřijme, i když mu Mac důvěřuje (např. v Klíčence nebo přes
  správu zařízení) – ohlásí, že certifikát brány není veřejně důvěryhodný.
- Spojení mezi bránou a počítačem je u NLA a TLS šifrované protokolem TLS. Zabezpečení RDP používá
  starší šifru RC4; automatika ho použije jen u počítače, který nic jiného nepřijme. S NLA navíc
  počítač ověří vaši kartu ještě před zobrazením přihlašovací obrazovky.
- Certifikát počítače si Distanto zapamatuje při prvním připojení. Když se později změní, připojení
  zastaví (**Certifikát počítače se změnil**). Tlačítkem **Důvěřovat novému certifikátu** ho přijměte,
  jen když správce počítače potvrdí, že byl obnoven, a jeho otisk SHA-256 souhlasí s otiskem v hlášce.
  S NLA přijme Distanto obnovený certifikát samo: počítač při přihlášení kartou (Kerberos) prokáže, že je
  to stále on, ještě než mu Distanto pošle vaše přihlašovací údaje.
- Automatické zabezpečení nikdy potichu nepřejde na slabší. Když počítač dřív přijímal TLS nebo NLA
  a teď nabízí jen slabší zabezpečení, Distanto se nepřipojí, dokud nekliknete na **Připojit se
  slabším zabezpečením**; bez potvrzení správce to nedělejte.

## Když něco nefunguje

| Hlášení | Co dělat |
|---|---|
| Na kartě nebyl nalezen certifikát | Vytáhněte kartu/token, znovu zasuňte a zkuste znovu. |
| Karta teď není k přihlášení dostupná | Karta neodpovídá, např. po probuzení počítače. Na Macu ji Distanto nejdřív zkusí samo obnovit; když se hláška přesto ukáže, kartu/token vytáhněte a znovu zasuňte. |
| Software pro čipovou kartu nebyl nalezen | Nainstalujte software určený pro vaši kartu – poradí vám s ním IT oddělení. |
| Vloženou kartu nelze přečíst | Karta je ve čtečce, ale nainstalovaný software ji nezná (např. obecný OpenSC místo software od vydavatele karty), nebo jde o jinou kartu. Pokud je to vaše přihlašovací karta, nainstalujte software určený pro ni, případně kartu vytáhněte a znovu zasuňte. |
| Chybný PIN | Zadejte správný PIN – opakované chyby kartu zablokují. |
| Karta přihlášení odmítla | PIN mohl být chybný, nebo selhala karta či čtečka. Vytáhněte kartu, vložte ji znovu a připojte se. Opakované chybné PINy kartu zablokují. |
| Karta je zablokovaná | Chybný PIN byl zadán příliš mnohokrát. Odblokujte kartu kódem PUK nebo kontaktujte IT oddělení. |
| PIN je potřeba zadat znovu | Od připojení byl u karty použit chybný PIN, nebo byl PIN změněn. Distanto proto dříve zadaný PIN znovu nepoužilo, aby se karta nezablokovala. Připojte se znovu a zadejte platný PIN. |
| Kartu právě používá jiné připojení nebo program | Počkejte, připojování bude samo pokračovat, jakmile bude karta volná. Pokud to trvá dlouho, zavřete programy, které kartu používají. |
| Typ klíče na kartě není podporován | K bráně se lze přihlásit jen kartou s klíčem RSA. Kontaktujte IT oddělení. |
| Bránu nelze kontaktovat | Zkontrolujte připojení k internetu a adresu brány. |
| Připojení nemá zadanou bránu | Distanto se připojuje jen přes bránu. Klikněte na **Upravit připojení** a doplňte adresu brány. |
| Spojení bylo přerušeno | Síť vypadla a obnovení se nepodařilo (nebo je v Nastavení vypnuté). Zkontrolujte připojení k internetu a připojte se znovu. |
| Modul čipové karty není od ověřeného vydavatele | Modul ke kartě nepochází od ověřeného výrobce. Použijte ho (**Použít tento modul…**), jen pokud víte, odkud je (např. od IT oddělení). |
| Modul čipové karty nastavený pro toto připojení nebyl nalezen | Opravte cestu v **Upravit připojení** (část Pokročilé), nebo ji nechte prázdnou. |
| Počítač vyžaduje silnější zabezpečení připojení | V nastavení připojení zvolte **Zabezpečení: Automaticky**. Pokud už je zvolené, počítač vyžaduje NLA, které se nepodařilo použít – postupujte podle hlášky, případně kontaktujte IT oddělení. |
| Počítač nabízí jen slabší zabezpečení připojení | Pokud to správce počítače změnil záměrně, klikněte na **Připojit se slabším zabezpečením**. Jinak se nepřipojujte a kontaktujte IT oddělení. |
| Certifikát počítače se změnil | Novému certifikátu důvěřujte, jen když správce potvrdí jeho obnovení a otisk (viz Bezpečnost). |
| Váš účet se k tomuto počítači nesmí připojit | Požádejte správce počítače o přidání do skupiny Uživatelé vzdálené plochy. |
| Čas na Macu (na tomto počítači) se liší od času v doméně | Zkontrolujte datum a čas (na Macu Nastavení systému → Obecné → Datum a čas, na Linuxu nastavení data a času v systému) a připojte se znovu. |
| Doména tento počítač nezná | V nastavení připojení zadejte celé jméno počítače s doménou (např. `pc01.example.com`). |
| Brána nepovoluje připojení k tomuto počítači | Zkontrolujte celé jméno počítače; pokud je správné, kontaktujte IT oddělení. |
| Brána je dočasně nedostupná | Brána je přetížená nebo v údržbě. Zkuste to za chvíli znovu. |
| Váš účet je zakázaný / zablokovaný, Platnost vašeho účtu skončila | Kontaktujte IT oddělení. |
| Počítač nemá licenci pro vzdálenou plochu | Kontaktujte IT oddělení. |
| Program vzdálené plochy neočekávaně skončil | Připojte se znovu. Pokud se to opakuje, nahlaste chybu v Issues a přiložte archiv z **Uložit log…** (viz níže). |
| Windows při přihlášení kartou ukáže chybu (např. „Hash generation … is not enabled on the server“) | Windows na tomto počítači přihlášení kartou nepřijímá. V nastavení připojení zvolte **Přihlášení do Windows: Jménem a heslem**. |
| Přihlášení k počítači kartou se nepovedlo | Připojte se znovu, Distanto se pak připojí bez NLA. Pokud počítač NLA vyžaduje, kontaktujte IT oddělení (brána potřebuje KDC proxy). |
| U tohoto připojení nelze použít NLA | Zadejte celé jméno počítače s doménou (např. `pc01.example.com`) a zkontrolujte připojení k internetu, případně k síti organizace (kvůli stažení certifikační autority karty). |
| Linux: Distanto nevidí čtečku ani kartu | Zkontrolujte, že běží služba čteček karet: `systemctl status pcscd.socket` (případně `sudo systemctl enable --now pcscd.socket`), a čtečku připojte znovu. |

Podrobnosti najdete v logu připojení: otevře ho tlačítko s dokumentem v záhlaví okna Distanto (na Macu také
menu **Okno → Log připojení**). Okno ukazuje log připojení, které je vybrané v seznamu. Ve výchozím zobrazení **Důležité** ukazuje
srozumitelně průběh připojení: varování oranžově (např. slabší zabezpečení RDP, výpadek sítě nebo
vyjmutí karty ze čtečky), chyby červeně. V zobrazení **Podrobnosti** uvidíte všechny řádky logu;
známé neškodné zprávy jsou šedé.
Tlačítko **Kopírovat log** zkopíruje to, co okno právě ukazuje (důležité zprávy, nebo celý log).
**Uložit log…** uloží archiv ZIP se třemi soubory – důležité zprávy (`important.txt`), celý log se všemi
podrobnostmi (`connection.log`) a anonymní diagnostické údaje (`diagnostics.txt`: verze aplikace a systému,
model počítače, displeje, software a typ karty, nastavení připojení bez adres) – abyste ho mohli poslat IT
oddělení. Jména počítače a brány, název připojení a účet Windows jsou v archivu nahrazené `***`, takže ho
můžete poslat bez úprav. Log nikdy neobsahuje PIN.
Logy posledních deseti připojení jsou také ve složce `~/Library/Logs/Distanto` (na Linuxu
`~/.local/state/distanto/logs`).

Chybu aplikace nebo námět nahlaste v [Issues](https://github.com/JK-SW/Distanto/issues) a přiložte archiv
z **Uložit log…** (zkopírovaný log jména počítače a brány obsahuje). Bezpečnostní problém hlaste neveřejně
([Report a vulnerability](https://github.com/JK-SW/Distanto/security/advisories/new)).

## Pro správce IT

Po delším používání (20 úspěšných připojení, nejdřív za týden) aplikace jednou nenápadně nabídne
podporu autora; po zavření se už nikdy neukáže. Nabídku lze na Macu plošně vypnout:

```sh
defaults write io.github.jk-sw.distanto DonationPromptDisabled -bool true
```

(nebo konfiguračním profilem pro doménu `io.github.jk-sw.distanto`). Na Linuxu ukončete Distanto a v souboru
`~/.config/io.github.jk_sw.Distanto.plist` daného uživatele doplňte dovnitř `<dict>` řádky
`<key>DonationPromptDisabled</key>` a `<true/>`.

**Zabezpečení připojení k počítači.** Distanto umí NLA, TLS i Zabezpečení RDP; automatika použije
nejsilnější, které počítač přijme. Doporučujeme NLA (jeden PIN, počítač ověří kartu před přihlášením).
NLA s kartou potřebuje:
- na bráně RD Gateway zveřejněnou službu KDC proxy (`https://<brána>/KdcProxy`), přes kterou Distanto
  ověří kartu u řadiče domény (Kerberos PKINIT),
- jméno počítače v DNS doméně Active Directory: realm je přípona jména velkými písmeny
  (`pc01.example.com` → `EXAMPLE.COM`); u počítače v jiné DNS zóně NLA selže a Distanto se připojí bez něj,
- certifikáty řadičů domény vydané pod stejnou kořenovou certifikační autoritou jako certifikáty karet
  (Distanto ji stáhne podle adres v certifikátu karty a uloží),
- uživatele s oprávněním přihlásit se přes Vzdálenou plochu,
- čas na Macu či počítači s Linuxem shodný s časem v doméně (Kerberos; jinak Distanto ohlásí rozdíl času
  a připojí se bez NLA).

Na počítači se zabezpečení nastavuje zásadami skupiny v **Konfigurace počítače → Šablony pro správu →
Součásti systému Windows → Služba Vzdálená plocha → Hostitel relace vzdálené plochy → Zabezpečení**:
„Require use of specific security layer for remote (RDP) connections“ = **SSL** a „Require user
authentication for remote connections by using Network Level Authentication“ = **Povoleno**.

**Linux:** balíčky se instalují z repozitáře `https://jk-sw.github.io/Distanto/deb` (APT, `stable main`) a
`https://jk-sw.github.io/Distanto/rpm` (DNF), které balíček nastaví sám (`/etc/apt/sources.list.d/distanto.sources`,
`/etc/yum.repos.d/distanto.repo`). Veřejný klíč repozitáře je v repozitáři projektu
(`app/linux-repository-key.asc`, otisk výše).
