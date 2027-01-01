ACME ?= acme
PYTHON ?= python3
PRG := build/omegaterm.prg
SYMBOLS := .obj/omegaterm.sym
SERIAL_PRGS := build/omegaterm-232.prg build/omegaterm-sl.prg build/omegaterm-up.prg
SERIAL_SYMBOLS := $(patsubst build/%.prg,.obj/%.sym,$(SERIAL_PRGS))
.PHONY: all ultimate-native turbo232 swiftlink userport serial disk web test clean
all: disk
ultimate-native: $(PRG)

$(PRG): $(wildcard source/*.asm) Makefile LICENSE
	mkdir -p build .obj
	$(ACME) -f cbm -I source -l $(SYMBOLS) -r .obj/omegaterm.lst -o $@ source/omegaterm.asm

# Separate binaries avoid touching unselected I/O devices. As with the
# native build, a fresh checkout may lack the symbols required by py65.
define serial_target
$(1): build/omegaterm-$(2).prg
build/omegaterm-$(2).prg: $$(wildcard source/*.asm) Makefile LICENSE
	mkdir -p build .obj
	$$(ACME) -DSERIAL=$(3) -f cbm -I source -l .obj/omegaterm-$(2).sym -r .obj/omegaterm-$(2).lst -o $$@ source/omegaterm.asm
.obj/omegaterm-$(2).sym: build/omegaterm-$(2).prg
	@test -f $$@ || $$(MAKE) -B $$<
endef
$(eval $(call serial_target,turbo232,232,232))
$(eval $(call serial_target,swiftlink,sl,38))
$(eval $(call serial_target,userport,up,56))

serial: $(SERIAL_PRGS)

disk: $(PRG) $(SERIAL_PRGS) directory/boards.csv tools/catalog.py tools/disk.py
	$(PYTHON) tools/disk.py

# The web terminal has nothing to build. This runs its tests.
web:
	cd web && npm ci --ignore-scripts --no-audit --no-fund && npm test && npm run smoke

# A fresh checkout contains the PRG but omits the assembler's symbol file.
$(SYMBOLS): $(PRG)
	@test -f $@ || $(MAKE) -B $(PRG)

test: $(SYMBOLS) $(SERIAL_SYMBOLS) disk
	$(PYTHON) -m unittest discover -s tests -v

clean:
	rm -f $(PRG) $(SERIAL_PRGS) build/omegaterm.d64 $(SYMBOLS) $(SERIAL_SYMBOLS) .obj/omegaterm.lst $(SERIAL_SYMBOLS:.sym=.lst)
