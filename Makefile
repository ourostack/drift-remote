.PHONY: bootstrap contract-test test test-iphone test-ipad ui-test coverage screenshots archive

bootstrap:
	./scripts/bootstrap.sh

contract-test:
	./scripts/test-project-contract.sh
	./scripts/test-release-contract.sh
	./scripts/test-icon-contract.sh
	./scripts/test-coverage-scope-contract.sh
	ruby ./scripts/test-coverage-policy.rb

test: bootstrap contract-test
	./scripts/test.sh

test-iphone: bootstrap
	xcodebuild test -project DriftRemote.xcodeproj -scheme "DriftRemote iPhone" -destination "$${DRIFT_IPHONE_DESTINATION:-platform=iOS Simulator,name=iPhone 17 Pro,OS=26.4}" -only-testing:DriftRemoteTests

test-ipad: bootstrap
	xcodebuild test -project DriftRemote.xcodeproj -scheme "DriftRemote iPad" -destination "$${DRIFT_IPAD_DESTINATION:-platform=iOS Simulator,name=iPad Pro 13-inch (M5),OS=26.4}" -only-testing:DriftRemoteTests

ui-test: bootstrap
	./scripts/ui-test.sh

coverage:
	./scripts/check-added-line-coverage.rb

screenshots: bootstrap
	./scripts/capture-screenshots.sh

archive: bootstrap
	./scripts/archive.sh
