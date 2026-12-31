<p align="center">
  <img width="160" src="docs/images/logo.svg" alt="">
</p>
<h1 align="center">Distanto</h1>
<p align="center">
  Vzdálená plocha Windows přes RD Gateway s přihlášením čipovou kartou – pro Mac a Linux.
</p>

<p align="center">
  <a href="https://github.com/JK-SW/Distanto/releases/latest"><img alt="Verze" src="https://img.shields.io/github/v/release/JK-SW/Distanto?label=verze"></a>
  <a href="https://github.com/JK-SW/Distanto/releases"><img alt="Stažení" src="https://img.shields.io/endpoint?url=https%3A%2F%2Fgist.githubusercontent.com%2FJK-SW%2Fb22909bf519d2842816131047d02276b%2Fraw%2FDistanto-downloads.json&label=sta%C5%BEen%C3%AD"></a>
  <a href="LICENSE"><img alt="Licence" src="https://img.shields.io/badge/licence-PolyForm%20Shield%201.0.0-blue"></a>
  <a href="docs/navod.cs.md#co-budete-potřebovat"><img alt="macOS 15+, Apple Silicon" src="https://img.shields.io/badge/macOS_15%2B-Apple_Silicon-lightgrey?logo=apple"></a>
  <a href="docs/navod.cs.md#linux"><img alt="Linux: Ubuntu, Fedora, RHEL" src="https://img.shields.io/badge/Linux-Ubuntu_%7C_Fedora_%7C_RHEL-lightgrey?logo=linux&logoColor=white"></a>
  <a href="https://github.com/JK-SW/Distanto/actions/workflows/ci.yml"><img alt="Testy" src="https://img.shields.io/github/actions/workflow/status/JK-SW/Distanto/ci.yml?branch=main&label=testy"></a>
  <a href="https://ko-fi.com/jirikubinek"><img alt="Ko-fi" src="https://img.shields.io/badge/Ko--fi-podpo%C5%99it-ff5e5b?logo=kofi&logoColor=white"></a>
</p>

<p align="center">
  <a href="https://github.com/JK-SW/Distanto/releases/latest">Stáhnout</a>
  ·
  <a href="docs/navod.cs.md">Návod</a>
  ·
  <a href="https://github.com/JK-SW/Distanto/issues/new/choose">Nahlásit chybu</a>
  ·
  <a href="CHANGELOG.md">Změny</a>
  ·
  <a href="README.en.md">English</a>
</p>

Aplikace pro Mac (Apple Silicon) a Linux, která připojí ke vzdálené ploše Windows přes **Vzdálenou bránu
(RD Gateway) s přihlášením čipovou kartou**. Klasičtí klienti pro Mac a Linux (Windows App, Remmina a další)
tento způsob přihlášení k bráně neumí. Distanto ano, včetně přihlášení kartou do samotného Windows.

- Velké tlačítko **Připojit**, nastavení připojení a import souborů `.rdp` od IT oddělení.
- Vlastní okno pro zadání PINu s ochranou proti nechtěnému chybnému PINu; PIN se nikde neukládá.
- Kontrola karty a certifikátu (upozorní na blížící se konec platnosti), srozumitelné chybové hlášky.
- Zabezpečení připojení k počítači NLA, TLS nebo Zabezpečení RDP, automaticky to nejsilnější, které
  počítač přijme; s NLA stačí jeden PIN i pro přihlášení do Windows.
- Přihlášení do Windows kartou, nebo jménem a heslem tam, kde Windows na počítači kartu nepřijme.
- Připojení k více počítačům najednou s přepínáním přímo v okně vzdálené plochy.
- Celá obrazovka, více monitorů, změna měřítka plochy za běhu, schránka (na Macu i soubory), zvuk, přesměrování karty
  do vzdálené plochy.
- Udržení připojení a obnovení po krátkém výpadku sítě bez nového PINu; počítač během připojení neusne.
- Na Linuxu balíčky .deb a .rpm, další verze pak přicházejí s aktualizacemi systému.
- Přehledný log připojení; uložený log (ZIP) je bez jmen počítače a brány, takže ho lze poslat bez úprav.
- Čeština, slovenština a angličtina.

<p align="center">
  <img width="720" src="docs/images/cs/main-window.png" alt="Hlavní okno Distanto">
</p>

## Stažení a instalace

Nejdřív nainstalujte software ke své čipové kartě s modulem PKCS#11 (např. **ProID+** od Monet+).

**Mac**
1. Stáhněte `Distanto-…-macOS-arm64.zip` z [posledního vydání](https://github.com/JK-SW/Distanto/releases/latest)
   a poklepáním ho rozbalte.
2. Přetáhněte **Distanto** do složky **Aplikace**.
3. Při prvním spuštění macOS aplikaci zablokuje, protože není notarizovaná Applem. Otevřete
   **Nastavení systému → Soukromí a zabezpečení** a klikněte na **Přesto otevřít**.
   (Proč a jak to změnit: [Podpora](#podpora).)

**Linux** (Ubuntu 24.04+, Linux Mint 22, Fedora 45, RHEL / AlmaLinux / Rocky Linux 10; 64bitový Intel či AMD)
1. Stáhněte z [posledního vydání](https://github.com/JK-SW/Distanto/releases/latest) balíček `.deb` (Ubuntu,
   Mint) nebo `.rpm` (Fedora, RHEL).
2. Nainstalujte ho: `sudo apt install ./distanto_…_amd64.deb`, nebo `sudo dnf install ./distanto-…x86_64.rpm`.
   Balíček nastaví repozitář Distanta, další verze pak přijdou s aktualizacemi systému.

Podrobný návod: [čeština](docs/navod.cs.md) · [slovenčina](docs/navod.sk.md) ·
[English](docs/user-guide.en.md). Změny v jednotlivých verzích: [CHANGELOG](CHANGELOG.md).

**Požadavky:** Mac s Apple Silicon (M1 a novější) a macOS 15 nebo novější, nebo počítač s Linuxem
(viz výše); software ke kartě s modulem PKCS#11.

## Podpora

Distanto je zdarma a takový zůstane. Pokud vám pomáhá, můžete autora podpořit na
[Ko-fi](https://ko-fi.com/jirikubinek).

Příspěvky půjdou nejdřív na **podpis aplikace od Applu** (Apple Developer Program, 99 USD ročně).
S ním macOS aplikaci při prvním spuštění neblokuje, odpadne krok **Přesto otevřít** a instalace
bude jednodušší pro všechny.

## Nahlášení problému

| Co se stalo | Kam to nahlásit |
|---|---|
| Něco nefunguje, chybná hláška, nápad na vylepšení | **Veřejně** v [Issues](https://github.com/JK-SW/Distanto/issues/new/choose) – vyberte *Chyba* nebo *Námět*. |
| Bezpečnostní problém: může někdo získat PIN, zneužít kartu, podvrhnout bránu nebo aktualizaci, obejít ochranu aplikace | **Neveřejně** přes [Report a vulnerability](https://github.com/JK-SW/Distanto/security/advisories/new) (vidí to jen autor). Ne do Issues. Podrobnosti v [SECURITY.md](SECURITY.md). |

Pokud si nejste jistí, hlaste neveřejně. Podporovaná je jen poslední verze – nejdřív aktualizujte
(na Macu **Distanto → Zkontrolovat aktualizace…**, na Linuxu aktualizacemi systému). K chybě přiložte archiv
z **Log připojení → Uložit log…** (na Macu v menu **Okno**, na Linuxu tlačítkem v záhlaví okna) –
obsahuje verzi Distanto a systému, software karty i log a jména počítače a brány, název připojení a účet Windows
jsou v něm nahrazená `***`, takže ho stačí přiložit bez úprav. Nikdy nepřikládejte PIN ani certifikát; skutečné
adresy brány a počítače v popisu a na snímcích nahraďte např. `gateway.example.com`.

## Licence

[PolyForm Shield 1.0.0](LICENSE): Distanto smí kdokoli zdarma používat (i firmy a úřady), zkoumat a upravovat,
nesmí ho ale nabízet ani prodávat jako vlastní či konkurenční produkt. Platí pro celý repozitář včetně úprav FreeRDP
v `patches/freerdp`. Verze vydané pod názvem CardGate (do 0.7.4) zůstávají pod Apache License 2.0. Příspěvky
(pull requesty) se přijímají po odsouhlasení [CLA](CLA.md).

Aplikace obsahuje upravený klient
[FreeRDP](https://github.com/FreeRDP/FreeRDP) a další komponenty s vlastními licencemi
(FreeRDP a OpenSSL – Apache 2.0, SDL a SDL_ttf – zlib, FreeType – FreeType License, cJSON a Sparkle
– MIT, MIT Kerberos – licence MIT a další podobné, viz jeho NOTICE; na Linuxu navíc Swift Crypto, Swift ASN.1
a Swift Certificates – Apache 2.0, ICU – Unicode License a část ikon Adwaita – LGPL 3 / CC BY-SA 3.0); jejich
texty jsou v aplikaci v okně **O aplikaci**.

## Vývoj s pomocí AI

Při vývoji Distanto byla použita umělá inteligence (Claude od Anthropicu): pomáhala s návrhem,
kódem, testy a dokumentací. Autor vývoj řídil, o změnách rozhodoval a aplikaci testoval se
skutečnou kartou.

Autor: Ing. Jiří Kubínek
