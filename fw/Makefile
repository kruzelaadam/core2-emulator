ifeq ($(origin CC),default)
CC := arm-none-eabi-gcc
endif
CFLAGS := -mcpu=cortex-m0plus -mthumb -Os -ffreestanding -nostdlib -Wall -Wextra -ffunction-sections -fdata-sections
LDFLAGS := -nostdlib -T linker.ld -Wl,--gc-sections
ELFS := happy.elf wdt_reset.elf blink.elf core_demo.elf boot0.elf

ifeq ($(OS),Windows_NT)
RM := del /Q
endif

.PHONY: all clean

all: $(ELFS)

happy.elf: happy.c regs.h linker.ld
	$(CC) $(CFLAGS) $(LDFLAGS) -o $@ happy.c

wdt_reset.elf: wdt_reset.c regs.h linker.ld
	$(CC) $(CFLAGS) $(LDFLAGS) -o $@ wdt_reset.c

blink.elf: blink.c regs.h linker.ld
	$(CC) $(CFLAGS) $(LDFLAGS) -o $@ blink.c

core_demo.elf: core_demo.c regs.h linker.ld
	$(CC) $(CFLAGS) $(LDFLAGS) -o $@ core_demo.c

boot0.elf: boot0.c regs.h linker.ld
	$(CC) $(CFLAGS) $(LDFLAGS) -o $@ boot0.c

clean:
	-$(RM) $(wildcard $(ELFS))
