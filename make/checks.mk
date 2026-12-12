.PHONY: validate validate-release

validate: RUST_TEST_TARGETS := -p avesd-core -p avesd-ffi -p avesd-desktop
validate: RECOVERY_TEST := scripts/release/release-recovery.test.ts
validate-release: RUST_TEST_TARGETS := --lib -p avesd-core
validate-release: SWIFT_TEST_ARGS := --filter UnitTests

validate validate-release:
	node --test scripts/maintenance/update.test.ts apps/macos/compile-localizations.test.ts $(RECOVERY_TEST)
ifeq ($(shell uname -s),Darwin)
	cargo test --locked $(RUST_TEST_TARGETS) --target-dir apps/macos/.build/rust/local
	$(MAKE) -C apps/macos test CHANNEL=local CONFIGURATION=debug SWIFT_TEST_ARGS="$(SWIFT_TEST_ARGS)"
else
	cargo test --locked $(RUST_TEST_TARGETS)
endif
