TOPLEVEL  = apb_slave_tb
RTL       = rtl/apb_slave.v
TB        = tb/apb_slave_tb.v
SIMDIR    = sim
OUT       = $(SIMDIR)/$(TOPLEVEL)

.PHONY: all run waves clean

all: run

$(SIMDIR):
	mkdir -p $(SIMDIR)

$(OUT): $(RTL) $(TB) | $(SIMDIR)
	iverilog -g2005 -Wall -o $(OUT) $(RTL) $(TB)

run: $(OUT)
	vvp $(OUT)

waves: $(OUT)
	vvp $(OUT)
	gtkwave $(SIMDIR)/apb_slave_tb.vcd &

clean:
	rm -rf $(SIMDIR)
