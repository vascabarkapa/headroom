# Headroom

Mala Mac app u menu baru. Kad testovi koje pokrene Claude (ili Codex) počnu da troše previše RAM-a, Headroom ih uspori ili pauzira, pa ih nastavi kad se memorija oslobodi. Sama ne gasi ništa.

## Pokretanje

Potrebni su macOS 12 ili noviji i Xcode Command Line Tools (instalacija ih zatraži ako ih nema).

```
cd putanja/do/Headroom
./install.sh      # sklopi, proveri i instaliraj u ~/Applications
./uninstall.sh    # ugasi i ukloni
./build.sh        # samo sklopi u build/Headroom.app
./test.sh         # testovi logike
```

## Kako odlučuje

Pragovi važe za podešavanje „Reaguj normalno“.

| Stanje | Kada | Šta radi |
|---|---|---|
| U redu | slobodno je bar 25% memorije | nastavlja pauzirane jedan po jedan, pa vraća punu brzinu |
| Tesno | slobodno je 20% ili manje, ili memorija brzo nestaje | usporava teške procese (prebacuje ih u pozadinski prioritet) |
| Kritično | slobodno je 10% ili manje, ili macOS javi kritičan pritisak | pauzira najtežu polovinu, a ostali rade punom brzinom |

- Dira samo procese veće od 100 MB koje su Claude ili Codex pokrenuli kroz shell.
- Ne dira sam Claude i Codex, njihove MCP servere, sistemske procese, app iz `/Applications`, baze, Docker, git i ssh.
- Dok memorije ima, čita samo njeno stanje na 3 sekunde, a procese pogleda na 15 sekundi. Kad zagusti, proverava svake sekunde.
- Pre svakog zahvata proverava da je to i dalje isti proces. Spisak pauziranih čuva na disku, pa ih posle pada app nastavlja pri sledećem pokretanju.

## Fajlovi

| Fajl | Šta je u njemu |
|---|---|
| `src/core.c`, `src/core.h` | logika: čiji je proces i kada se usporava, pauzira i nastavlja; bez macOS poziva |
| `src/mac.c`, `src/mac.h` | čitanje memorije i procesa, usporavanje i signali |
| `src/app.m` | ikonica, meni, podešavanja, dnevnik, srpski i engleski natpisi |
| `src/Info.plist` | podaci o app i verzija |
| `tests/test_core.c` | testovi prepoznavanja procesa i simulacija velikih testova |

Pragovi se menjaju u `loadSettings` (`src/app.m`), a lista procesa koje ne dira u `core_protected` (`src/core.c`).

## Gde šta čuva

- Dnevnik: `~/Library/Logs/Headroom.log`
- Automatsko pokretanje: `~/Library/LaunchAgents/local.headroom.plist`
- Stanje: `~/Library/Application Support/Headroom`

## Ograničenja

- Pauziran test može da padne zbog timeouta ako pauza potraje. Dnevnik pokazuje šta je i kada pauzirano.
- Ne vidi testove koji rade u virtuelnoj mašini ili Dockeru, ni komande koje sam pokreneš u Terminalu.
