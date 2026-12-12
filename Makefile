
RTL := $(sort $(wildcard rtl/*.v rtl/*/*.v))
TOP := care_power_hub
BUILD ?= /tmp/care-power-hub
IVERILOG ?= iverilog
VVP ?= vvp
YOSYS ?= yosys

.PHONY: test synth acceptance clean

$(BUILD):
	mkdir -p "$@"

$(BUILD)/hub_tb: $(RTL) rtl/hub_codes.vh tests/hub_tb.v tests/hub_scenarios.vh | $(BUILD)
	$(IVERILOG) -g2012 -Wall -Wno-timescale -Irtl -s hub_tb -o "$@" $(RTL) tests/hub_tb.v

$(BUILD)/supply_tb: $(RTL) rtl/hub_codes.vh tests/supply_tb.v | $(BUILD)
	$(IVERILOG) -g2012 -Wall -Wno-timescale -Irtl -s supply_tb -o "$@" $(RTL) tests/supply_tb.v

test: $(BUILD)/hub_tb $(BUILD)/supply_tb
	$(VVP) "$(BUILD)/supply_tb"
	$(VVP) "$(BUILD)/hub_tb" +case=all

synth: | $(BUILD)
	$(YOSYS) -Q -l "$(BUILD)/synth.log" -p 'read_verilog -Irtl $(RTL); hierarchy -check -top $(TOP); proc; select -assert-none t:$$dlatch t:$$adlatch t:$$dlatchsr; synth -top $(TOP) -flatten; check -assert; select -assert-none t:$$_DLATCH_*; select -assert-max 24000 t:*; stat; write_json $(BUILD)/hub.json'

acceptance: $(BUILD)/hub_tb
	$(VVP) "$(BUILD)/hub_tb" +case=handover +vcd=$(BUILD)/handover.vcd
	$(VVP) "$(BUILD)/hub_tb" +case=incident +vcd=$(BUILD)/incident.vcd

clean:
	rm -f "$(BUILD)/hub_tb" "$(BUILD)/supply_tb" "$(BUILD)/synth.log" "$(BUILD)/hub.json" "$(BUILD)/handover.vcd" "$(BUILD)/incident.vcd"



