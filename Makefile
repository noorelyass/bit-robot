APP := build/Build/Products/Debug/Robot.app

.PHONY: project build run test clean logs

project:
	xcodegen generate

build: project
	xcodebuild -project Robot.xcodeproj -scheme Robot -configuration Debug \
		-derivedDataPath build -quiet build

run: build
	-pkill -x Robot
	open "$(APP)"

test:
	swift test --package-path Packages/RobotKit

logs:
	log stream --predicate 'subsystem == "com.noorelyass.robot"' --level debug

clean:
	rm -rf build Robot.xcodeproj Packages/RobotKit/.build
