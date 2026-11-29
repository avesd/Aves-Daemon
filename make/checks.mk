.PHONY: validate

RUST_TESTS := cargo test --locked -p avesd-core -p avesd-ffi

validate:
	node --test scripts/maintenance/update.test.ts scripts/release/release-recovery.test.ts apps/macos/compile-localizations.test.ts
ifeq ($(shell uname -s),Darwin)
	$(RUST_TESTS) --target-dir apps/macos/.build/rust/local
	$(MAKE) -C apps/macos test CHANNEL=local CONFIGURATION=debug
else
	$(RUST_TESTS)
endif
