FLASH = C128DCR-U32-Z80-DIAGNOSTIC-64K.bin
FLASH16 = C128-U35-Z80-DIAGNOSTIC-16K.bin
FLASH32 = C128DCR-U32-Z80-DIAGNOSTIC-32K.bin
SHA256SUM := $(if $(shell command -v sha256sum),sha256sum,shasum -a 256)
PARTS = build/boot.bin build/low.bin build/expansion.bin
KERNAL = build/vice-kernal.bin
K64_LIB = tools/kernal64/kernal64/lib
Z64K_JAR = tools/z64k/Z64K.jar
Z64K_RES = build/alt/resources/c128
LOCAL_PASMO := tools/pasmo-$(shell uname -s)-$(shell uname -m)/pasmo
PASMO ?= $(or $(shell command -v pasmo),$(LOCAL_PASMO))
X128 ?= $(or $(firstword $(wildcard $(CURDIR)/tools/vice/bin/x128)),$(shell command -v x128))
CHECK_X128 ?= $(X128)
EMU = $(abspath build/emulator)
VICE_ARGS = -default -model c128dcr -machinetype 0 -kernal "$(abspath $(KERNAL))" +go64 +hidevdcwindow -drive8type 0
VICE_ARGS += -raminitstartrandom 1 -raminitrepeatrandom 1
# These ROMs are unused by the diagnostic. Supply explicit FF placeholders
# so emulator startup never depends on a separately installed ROM set.
VICE_ARGS += -basiclo "$(EMU)/basic16.bin" -basichi "$(EMU)/basic16.bin" \
              -basic64 "$(EMU)/unused8.bin" -kernal64 "$(EMU)/unused8.bin" \
              $(foreach lang,de fi fr it no se ch,-kernal$(lang) "$(abspath $(KERNAL))") \
              $(foreach opt,chargen chargde chargfr chargno chargse chargch,-$(opt) "$(EMU)/unused8.bin")
.DEFAULT_GOAL := all
.DELETE_ON_ERROR:
.PHONY: all clean vice kernal64 z64k check check-full check-configs check-countdowns help love tools-vice check-images
all: $(FLASH16) $(FLASH32) $(FLASH) $(KERNAL) build/emulator/unused8.bin build/emulator/basic16.bin

$(LOCAL_PASMO): scripts/build-pasmo.sh
	sh "$<" "$@"

clean:
	$(RM) -r build
	$(RM) $(FLASH16) $(FLASH32) $(FLASH)

build/emulator/unused8.bin build/emulator/basic16.bin &: image.py
	mkdir -p build/emulator
	python3 -c 'from pathlib import Path; p=Path("build/emulator"); (p/"unused8.bin").write_bytes(b"\xff"*8192); (p/"basic16.bin").write_bytes(b"\xff"*16384)'

build/low.bin build/low.sym &: low.asm $(PASMO)
	mkdir -p build
	"$(PASMO)" --bin $< build/low.bin build/low.sym

build/boot.bin build/boot.sym &: boot.asm build/low.bin glyphs.inc video_tables.inc $(PASMO)
	mkdir -p build
	"$(PASMO)" --bin $< build/boot.bin build/boot.sym

build/expansion.bin build/expansion.sym &: expansion.asm $(PASMO)
	mkdir -p build
	"$(PASMO)" --bin $< build/expansion.bin build/expansion.sym

$(FLASH16): $(PARTS) image.py
	python3 image.py 16 "$@"

$(FLASH32): $(PARTS) image.py
	python3 image.py 32 "$@"

$(FLASH): $(PARTS) image.py
	python3 image.py 64 "$@"

$(KERNAL): $(FLASH16)
	mkdir -p build
	cp "$<" "$@"

vice: all
	$(X128) $(VICE_ARGS)

tools/kernal64-dist.zip:
	curl -fL https://github.com/abbruzze/kernal64/releases/download/v1.9.0/kernal64-dist.zip -o $@
	echo '36d79591028a04362ff436cf7eee067922f7e480816db4cf2dee3efea9503896  $@' | $(SHA256SUM) -c -

$(K64_LIB)/kernal64.jar: tools/kernal64-dist.zip
	unzip -oq $< kernal64_install.zip -d tools/kernal64
	unzip -oq tools/kernal64/kernal64_install.zip -d tools/kernal64
	touch $@

kernal64: $(KERNAL) $(K64_LIB)/kernal64.jar
	mkdir -p build/alt/home
	java -Duser.home="$(abspath build/alt/home)" -Djava.library.path="$(abspath $(K64_LIB))" -cp "$(K64_LIB)/*" ucesoft.cbm.c128.C128 --kernel128 "$(abspath $(KERNAL))" --warp true

$(Z64K_JAR):
	mkdir -p $(@D)
	curl -fL https://www.z64k.com/resources/version3/Z64K.jar -o $@
	echo '2bbb8276ae1580bf42c0649d3102600c42ed7ea10e17eca5c4f4036a7ccbe0a4  $@' | $(SHA256SUM) -c -

# Override the base KERNAL and the stock revision delta on the Java resource path.
z64k: $(KERNAL) $(Z64K_JAR)
	mkdir -p $(Z64K_RES) build/alt/zhome
	cp $(KERNAL) $(Z64K_RES)/kernal.318020-03.bin
	: > $(Z64K_RES)/kernal.318020-05
	java -Duser.home="$(abspath build/alt/zhome)" -cp "build/alt/resources:$(Z64K_JAR)" portal.Z64K c128 -warp -vdc -vdc64kb

check: all build/boot.sym build/low.sym
	REQUIRE_FULL=1 VICE_GUI_CHECK=1 python3 check.py $(CHECK_X128) $(VICE_ARGS)

check-full: all build/boot.sym build/low.sym build/expansion.sym
	REQUIRE_FULL=1 VICE_GUI_CHECK=1 python3 check.py $(X128) $(VICE_ARGS)

check-configs: all build/expansion.sym
	CHECK_CONFIGS=1 VICE_GUI_CHECK=1 python3 check.py $(X128) $(VICE_ARGS)

check-countdowns: all build/boot.sym build/expansion.sym
	python3 check_countdowns.py $(X128) $(VICE_ARGS)

tools-vice:
	sh scripts/build-vice.sh

check-images: all build/boot.sym
	python3 check_images.py

help:
	@echo "make        Build U35 (16 KiB) and U32 (32/64 KiB) diagnostic images"
	@echo "make clean  Remove build outputs and generated ROM images"
	@echo "make tools-vice  Build unmodified VICE 3.8 locally in tools/vice"
	@echo "make check-images  Check ROM layout and FF padding"
	@echo "make vice   Launch x128"
	@echo "make kernal64 / make z64k  Launch an alternative C128 emulator"
	@echo "make check  Check the ROM, RAM test, and keyboard scan"
	@echo "make check-full  Check all 64 KiB of bank 0 in GUI x128"
	@echo "make check-configs  Check RAM banks and VRAM in four configurations"
	@echo "make check-countdowns  Check unattended 20-second waits without CIA timers"
	@echo "make love   Print a message"

love:
	@echo "not love, eh?"
