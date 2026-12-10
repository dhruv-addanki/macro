import XCTest

@MainActor
final class MacroUITests: XCTestCase {
    func testCenterMealActionAndFourTabs() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        app.launch()
        let log = app.buttons["addMeal"]
        XCTAssertTrue(log.waitForExistence(timeout: 15))
        let row = ["tabHome", "tabProgress", "addMeal", "tabWorkout", "tabProfile"].map { app.buttons[$0] }
        for button in row { XCTAssertTrue(button.isHittable) }
        for (left, right) in zip(row, row.dropFirst()) {
            XCTAssertLessThanOrEqual(left.frame.maxX, right.frame.minX)
        }
        XCTAssertEqual(log.frame.midX, app.frame.midX, accuracy: 2)
        XCTAssertEqual(log.frame.midY, row[1].frame.midY, accuracy: 2)
        XCTAssertEqual(app.buttons.matching(identifier: "addMeal").count, 1)
        XCTAssertFalse(app.tabBars.firstMatch.exists)
        attach(app, "Centered meal action on Home")

        app.buttons["tabProgress"].tap()
        XCTAssertTrue(app.staticTexts["progressDates"].waitForExistence(timeout: 5))
        log.tap()
        XCTAssertTrue(app.buttons["recordMeal"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["recordingInput"].exists)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.staticTexts["progressDates"].waitForExistence(timeout: 5))
        app.buttons["tabProfile"].tap()
        XCTAssertTrue(app.buttons["targetCalories"].waitForExistence(timeout: 5))
        app.buttons["tabHome"].tap()
        XCTAssertTrue(app.staticTexts["dailyCalories"].waitForExistence(timeout: 5))
    }

    func testWorkoutCanBeLoggedEditedAndDeleted() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        app.launch()
        XCTAssertTrue(app.buttons["tabWorkout"].waitForExistence(timeout: 15))
        app.buttons["tabWorkout"].tap()
        XCTAssertTrue(app.staticTexts["No workouts logged"].waitForExistence(timeout: 5))
        attach(app, "Workout empty state")
        app.buttons["addWorkout"].tap()
        let save = app.buttons["saveWorkout"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        XCTAssertFalse(save.isEnabled)
        let name = app.textFields["workoutName"]
        name.tap()
        name.typeText("Strength training")
        save.tap()
        let workout = app.buttons["workoutEntry"].firstMatch
        XCTAssertTrue(workout.waitForExistence(timeout: 5))
        XCTAssertTrue(workout.label.contains("30 min"))
        attach(app, "Workout history and centered meal action")
        app.buttons["tabHome"].tap()
        XCTAssertTrue(app.staticTexts["dailyCalories"].label.hasPrefix("0"))
        app.buttons["tabWorkout"].tap()
        workout.tap()
        let duration = app.textFields["workoutDuration"]
        XCTAssertTrue(duration.waitForExistence(timeout: 5))
        duration.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.5)).tap()
        duration.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 2) + "45")
        XCTAssertEqual(duration.value as? String, "45")
        XCTAssertTrue(save.isEnabled)
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 5))
        XCTAssertTrue(workout.waitForExistence(timeout: 5))
        XCTAssertTrue(workout.label.contains("45 min"))
        workout.tap()
        app.buttons["Delete workout"].tap()
        app.buttons["Delete"].tap()
        XCTAssertTrue(app.staticTexts["No workouts logged"].waitForExistence(timeout: 5))
    }

    func testPlusOpensComposerWithoutRecordingAndRejectsBlankSend() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        app.launch()
        XCTAssertTrue(app.buttons["addMeal"].waitForExistence(timeout: 15))
        app.buttons["addMeal"].tap()
        XCTAssertTrue(app.buttons["addPhotos"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["recordMeal"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["recordingInput"].exists)
        XCTAssertFalse(app.buttons["sendMeal"].isEnabled)
        XCTAssertTrue(app.staticTexts["sendHint"].label.contains("before sending"))
        attach(app, "Empty photo and voice composer")
        app.buttons["Cancel"].tap()
        XCTAssertFalse(app.staticTexts["Unfinished meal"].exists)
    }

    func testPhotoSourcesOfferLibraryAndCamera() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Camera unavailability is checked only on the simulator.")
        #else
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        app.launch()
        XCTAssertTrue(app.buttons["addMeal"].waitForExistence(timeout: 15))
        app.buttons["addMeal"].tap()
        app.buttons["addPhotos"].tap()
        XCTAssertTrue(app.buttons["Photo Library"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Take Photo"].exists)
        app.buttons["Photo Library"].tap()
        let cancel = app.buttons.matching(NSPredicate(format: "label == 'Cancel'")).allElementsBoundByIndex.first { $0.isHittable }
        XCTAssertNotNil(cancel, app.debugDescription)
        attach(app, "Native Photos library picker")
        cancel?.tap()
        app.buttons["addPhotos"].tap()
        app.buttons["Take Photo"].tap()
        XCTAssertTrue(app.staticTexts["errorMessage"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["errorMessage"].label.contains("camera is not available"))
        XCTAssertFalse(app.buttons["sendMeal"].isEnabled)
        app.buttons["Cancel"].tap()
        #endif
    }

    func testPhotoOnlyDraftRecoveryAndSubmission() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--composer-photos"]
        app.launch()
        XCTAssertTrue(app.staticTexts["photoCount"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["sendMeal"].isEnabled)
        attach(app, "Photo-only composer")
        app.buttons["keepMealDraft"].tap()
        XCTAssertTrue(app.staticTexts["Unfinished meal"].waitForExistence(timeout: 5))
        app.staticTexts["Unfinished meal"].tap()
        XCTAssertTrue(app.staticTexts["photoCount"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["photoCount"].label.contains("1/10"))
        submitMeal(app)
        XCTAssertTrue(app.buttons["mealCard"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["dailyCalories"].label.contains("205"))
    }

    func testSystemPhotoSelectionAndSubmission() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Seed a simulator with the synthetic fixture; never select a personal photo for this test.")
        #else
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        app.launch()
        XCTAssertTrue(app.buttons["addMeal"].waitForExistence(timeout: 15))
        app.buttons["addMeal"].tap()
        app.buttons["addPhotos"].tap()
        app.buttons["Photo Library"].tap()
        let photo = app.images.matching(NSPredicate(format: "identifier == 'PXGGridLayout-Info' OR label BEGINSWITH 'Photo,'")).firstMatch
        guard photo.waitForExistence(timeout: 15) else {
            throw XCTSkip("Seed the simulator Photos library with fixtures/nutrition-label.jpg for picker selection coverage.")
        }
        attach(app, "Photos picker with synthetic label")
        photo.tap()
        let add = app.navigationBars["Photos"].buttons["Add"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        XCTAssertTrue(add.isEnabled)
        add.tap()
        XCTAssertTrue(app.staticTexts["photoCount"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["sendMeal"].isEnabled)
        attach(app, "Imported system photo")
        submitMeal(app)
        XCTAssertTrue(app.buttons["mealCard"].firstMatch.waitForExistence(timeout: 10))
        #endif
    }

    func testCombinedPhotoTextContextAndRemovePhoto() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--composer-photos", "--composer-text"]
        app.launch()
        XCTAssertTrue(app.staticTexts["photoCount"].waitForExistence(timeout: 15))
        XCTAssertTrue((app.textViews["mealDescription"].value as? String)?.contains("two servings") == true)
        attach(app, "Combined photo and voice text composer")
        app.buttons["removePhoto0"].tap()
        XCTAssertFalse(app.staticTexts["photoCount"].exists)
        XCTAssertTrue(app.buttons["sendMeal"].isEnabled)
        submitMeal(app)
        XCTAssertTrue(app.buttons["mealCard"].firstMatch.waitForExistence(timeout: 10))
    }

    func testLargeTypeComposer() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--composer-photos", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        XCTAssertTrue(app.staticTexts["photoCount"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["sendMeal"].isHittable)
        attach(app, "Large text photo composer")
        submitMeal(app)
        let dismissed = app.buttons["sendMeal"].waitForNonExistence(timeout: 10)
        attach(app, "Large text after submitting")
        XCTAssertTrue(dismissed)
        XCTAssertTrue(app.staticTexts["dailyCalories"].label.contains("205"))
    }

    func testRedesignScreensDetailsAndHistoricalRange() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--redesign-fixtures"]
        app.launch()
        XCTAssertTrue(app.buttons["toggleMealDetails"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["dailyCalories"].label.contains("2,684"))
        attach(app, "Redesign Home")
        app.buttons["toggleMealDetails"].tap()
        XCTAssertEqual(app.buttons["mealCard"].firstMatch.value as? String, "Expanded")
        attach(app, "Redesign expanded meal")
        app.buttons["toggleMealDetails"].tap()
        XCTAssertEqual(app.buttons["mealCard"].firstMatch.value as? String, "Collapsed")
        app.buttons["tabProgress"].tap()
        XCTAssertTrue(app.staticTexts["Calories"].waitForExistence(timeout: 5))
        attach(app, "Redesign Progress")
        let currentDates = app.staticTexts["progressDates"].label
        app.buttons["Previous period"].tap()
        XCTAssertNotEqual(app.staticTexts["progressDates"].label, currentDates)
        app.buttons["Current period"].tap()
        XCTAssertEqual(app.staticTexts["progressDates"].label, currentDates)
        app.segmentedControls["progressRange"].buttons["30 days"].tap()
        XCTAssertTrue(app.staticTexts["4 of 30 days logged"].exists)
        app.swipeUp()
        attach(app, "Redesign lower charts")
        app.buttons["tabProfile"].tap()
        XCTAssertTrue(app.buttons["targetCalories"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["targetCalories"].label.contains("3,300"))
        attach(app, "Redesign Profile")
        app.swipeUp()
        attach(app, "Redesign Profile preferences")
        app.buttons["privacySettings"].tap()
        XCTAssertTrue(app.buttons["Export diary"].waitForExistence(timeout: 5))
        attach(app, "Redesign Privacy")
        app.buttons["Done"].tap()
    }

    func testSwipingOverCardsOnlyChangesTheDay() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--redesign-fixtures"]
        app.launch()
        let panel = app.buttons["openNutrients"]
        XCTAssertTrue(panel.waitForExistence(timeout: 15))
        reveal(panel, in: app)
        let day = app.staticTexts["selectedDate"].label
        panel.swipeLeft()
        XCTAssertFalse(app.buttons["Done"].waitForExistence(timeout: 2), "Swiping over the Nutrients card must not open it")
        XCTAssertNotEqual(app.staticTexts["selectedDate"].label, day)
        attach(app, "After swiping over the Nutrients card")
        app.swipeRight()
        XCTAssertEqual(app.staticTexts["selectedDate"].label, day)

        let meal = app.buttons["mealCard"].firstMatch
        reveal(meal, in: app)
        let state = meal.value as? String
        meal.swipeRight()
        XCTAssertNotEqual(app.staticTexts["selectedDate"].label, day)
        app.swipeLeft()
        XCTAssertEqual(app.staticTexts["selectedDate"].label, day)
        XCTAssertEqual(app.buttons["mealCard"].firstMatch.value as? String, state, "Swiping over a meal must not expand or collapse it")

        // A plain tap still opens the breakdown.
        reveal(panel, in: app)
        panel.tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5))
    }

    func testMealCardButtonsWork() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--redesign-fixtures"]
        app.launch()
        let cards = app.buttons.matching(identifier: "mealCard")
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 15))
        cards.firstMatch.tap()
        XCTAssertEqual(cards.firstMatch.value as? String, "Expanded")

        // Pencil on a food opens the composer for that food.
        let pencil = app.buttons["editFood0"].firstMatch
        reveal(pencil, in: app)
        pencil.tap()
        XCTAssertTrue(app.textViews["mealDescription"].waitForExistence(timeout: 5), "Food pencil did nothing")
        app.navigationBars.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(app.textViews["mealDescription"].waitForNonExistence(timeout: 5))

        // Edit opens the composer for the whole meal.
        let edit = app.buttons["editMeal"].firstMatch
        reveal(edit, in: app)
        edit.tap()
        XCTAssertTrue(app.textViews["mealDescription"].waitForExistence(timeout: 5), "Edit did nothing")
        app.navigationBars.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(app.textViews["mealDescription"].waitForNonExistence(timeout: 5))

        // Edit manually opens the manual editor.
        let manual = app.buttons["editMealManually"].firstMatch
        reveal(manual, in: app)
        manual.tap()
        XCTAssertTrue(app.buttons["saveManualMeal"].waitForExistence(timeout: 5), "Edit manually did nothing")
        app.navigationBars.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(app.buttons["saveManualMeal"].waitForNonExistence(timeout: 5))

        // Delete asks first, then removes the meal. Use the last meal of the day: its
        // confirmation used to have nowhere to show, so the trash button did nothing.
        app.buttons["toggleMealDetails"].tap()
        for _ in 0..<6 { app.swipeUp() }
        let last = app.buttons.matching(NSPredicate(format: "identifier == 'mealCard' AND label BEGINSWITH 'Paneer'")).firstMatch
        XCTAssertTrue(last.waitForExistence(timeout: 5))
        let deletes = app.buttons.matching(identifier: "deleteMeal")
        let delete = deletes.element(boundBy: deletes.count - 1)
        reveal(delete, in: app)
        delete.tap()
        let confirm = app.buttons["Delete meal"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "Delete did not ask to confirm")
        XCTAssertTrue(confirm.isHittable)
        attach(app, "Delete meal confirmation")
        confirm.tap()
        XCTAssertTrue(app.staticTexts["Meal deleted"].waitForExistence(timeout: 5) || app.buttons["undoChange"].waitForExistence(timeout: 1))
        XCTAssertTrue(last.waitForNonExistence(timeout: 5))
        attach(app, "After deleting the last meal")
    }

    func testNutrientScreens() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--redesign-fixtures"]
        app.launch()
        let panel = app.buttons["openNutrients"]
        XCTAssertTrue(panel.waitForExistence(timeout: 15))
        reveal(panel, in: app)
        // The AI line replaces the rule-based note once it arrives, on one line.
        let aiLine = NSPredicate(format: "label CONTAINS %@", "Lunch was salty")
        expectation(for: aiLine, evaluatedWith: panel)
        waitForExpectations(timeout: 10)
        attach(app, "Nutrients panel on Home")
        panel.tap()
        let sodium = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Sodium")).firstMatch
        XCTAssertTrue(sodium.waitForExistence(timeout: 5))
        attach(app, "Nutrients breakdown")
        reveal(sodium, in: app)
        sodium.tap()
        XCTAssertTrue(app.staticTexts["Paneer, rice and dal"].waitForExistence(timeout: 5))
        attach(app, "Sodium food sources")
        app.swipeUp()
        attach(app, "Nutrients breakdown vitamins")
        app.buttons["Done"].tap()

        XCTAssertTrue(app.buttons["toggleMealDetails"].waitForExistence(timeout: 5))
        app.buttons["toggleMealDetails"].tap()
        let details = app.buttons["Nutrition & estimate details"].firstMatch
        reveal(details, in: app)
        details.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Minerals:")).firstMatch.waitForExistence(timeout: 5))
        attach(app, "Meal nutrient details")

        app.buttons["tabProgress"].tap()
        let averages = app.descendants(matching: .any)["nutrientAverages"].firstMatch
        XCTAssertTrue(averages.waitForExistence(timeout: 5))
        reveal(averages, in: app)
        attach(app, "Progress nutrient averages")
        app.swipeUp()
        attach(app, "Progress nutrient averages, lower")
    }

    func testRedesignVoicePresentation() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--redesign-fixtures", "--redesign-voice"]
        app.launch()
        XCTAssertTrue(app.buttons["sendMeal"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.descendants(matching: .any)["recordingInput"].exists)
        attach(app, "Redesign voice reference")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["addMeal"].waitForExistence(timeout: 5))
    }

    func testTypedLogCorrectionUndoAndNavigation() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        app.launch()
        XCTAssertTrue(app.buttons["typeMeal"].waitForExistence(timeout: 15))
        attach(app, "Home empty")
        app.buttons["typeMeal"].tap()
        let description = app.textViews["mealDescription"]
        XCTAssertTrue(description.waitForExistence(timeout: 5))
        description.tap()
        description.typeText("I ate a banana and Greek yogurt")
        submitMeal(app)
        let card = app.buttons["mealCard"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["dailyCalories"].label.contains("205"))
        app.buttons["Dismiss"].firstMatch.tap()
        card.tap()
        attach(app, "Expanded meal")
        reveal(app.buttons["editMeal"], in: app)
        app.buttons["editMeal"].tap()
        let correction = app.textViews["mealDescription"]
        XCTAssertTrue(correction.waitForExistence(timeout: 5))
        correction.tap()
        correction.typeText("Actually half of that")
        submitMeal(app)
        XCTAssertTrue(app.buttons["undoChange"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["dailyCalories"].label.contains("102"))
        app.buttons["undoChange"].tap()
        XCTAssertTrue(app.staticTexts["dailyCalories"].label.contains("205"))
        app.buttons["tabProgress"].tap()
        XCTAssertTrue(app.staticTexts["Calories"].waitForExistence(timeout: 5))
        attach(app, "Progress")
        app.buttons["tabProfile"].tap()
        XCTAssertTrue(app.buttons["targetCalories"].waitForExistence(timeout: 5))
        attach(app, "Profile")
        app.buttons["targetCalories"].tap()
        XCTAssertTrue(app.buttons["saveGoals"].waitForExistence(timeout: 5))
        app.buttons["Cancel"].tap()
    }

    func testComposerClarifiesAndUndoesMixedDiaryChanges() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--diary-batch-ui"]
        app.launch()
        let addManually = app.buttons["addManually"]
        XCTAssertTrue(addManually.waitForExistence(timeout: 15))
        addManually.tap()
        let name = app.textFields["foodName0"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Sandwich")
        replace(app.textFields["foodCalories0"], with: "400")
        app.buttons["saveManualMeal"].tap()
        XCTAssertTrue(app.buttons["mealCard"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["Dismiss"].firstMatch.tap()

        app.buttons["addMeal"].tap()
        let description = app.textViews["mealDescription"]
        XCTAssertTrue(description.waitForExistence(timeout: 5))
        description.tap()
        description.typeText("Log a banana and change the sandwich to 200 calories.")
        submitMeal(app)
        let question = app.descendants(matching: .any)["mealClarification"].firstMatch
        XCTAssertTrue(question.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["sendMeal"].isEnabled)
        XCTAssertTrue(app.staticTexts["dailyCalories"].label.hasPrefix("400"))
        attach(app, "Compound meal clarification")

        description.tap()
        description.typeText(" It was today.")
        submitMeal(app)
        let undo = app.buttons["undoChange"]
        XCTAssertTrue(undo.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["dailyCalories"].label.hasPrefix("305"))
        attach(app, "Compound meal result")
        undo.tap()
        XCTAssertTrue(app.staticTexts["dailyCalories"].label.hasPrefix("400"))
    }

    func testCalculatedGoalAndFixedCalorieOverride() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--redesign-fixtures"]
        app.launch()
        let profile = app.buttons.matching(NSPredicate(format: "identifier == %@ OR label == %@", "tabProfile", "Profile")).firstMatch
        XCTAssertTrue(profile.waitForExistence(timeout: 10))
        profile.tap()
        let calculate = app.buttons["calculateGoal"]
        XCTAssertTrue(calculate.waitForExistence(timeout: 5))
        reveal(calculate, in: app)
        calculate.tap()
        let saveEstimate = app.buttons["Calculate & save"]
        XCTAssertTrue(saveEstimate.waitForExistence(timeout: 5))
        let preview = app.descendants(matching: .any)["estimatedCalorieGoal"].firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        XCTAssertEqual(preview.value as? String, "3,200 kcal/day")
        saveEstimate.tap()

        let target = app.buttons["targetCalories"]
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        XCTAssertTrue(target.label.contains("3,200"))
        target.tap()
        let calories = app.textFields["goalCalories"]
        XCTAssertTrue(calories.waitForExistence(timeout: 5))
        let splitMode = app.segmentedControls["macroSplitMode"]
        XCTAssertTrue(splitMode.exists)
        XCTAssertTrue(splitMode.buttons["Auto"].isSelected)
        replace(calories, with: "3000")
        app.buttons["saveGoals"].tap()
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        XCTAssertTrue(target.label.contains("3,000"))
        XCTAssertTrue(app.buttons["targetProtein"].label.contains("119"))
        XCTAssertTrue(app.buttons["targetFat"].label.contains("100"))
        XCTAssertTrue(app.buttons["targetCarbs"].label.contains("406"))

        // Manual split: 20/25/55 at 3000 kcal, and Save stays off until the split totals 100%.
        target.tap()
        XCTAssertTrue(splitMode.waitForExistence(timeout: 5))
        splitMode.buttons["Manual"].tap()
        let protein = app.textFields["splitProteinPercent"]
        XCTAssertTrue(protein.waitForExistence(timeout: 5))
        replace(protein, with: "30")
        XCTAssertFalse(app.buttons["saveGoals"].isEnabled)
        XCTAssertTrue(app.descendants(matching: .any)["splitTotal"].firstMatch.label.contains("110"))
        replace(protein, with: "20")
        replace(app.textFields["splitFatPercent"], with: "25")
        replace(app.textFields["splitCarbsPercent"], with: "55")
        XCTAssertTrue(app.buttons["saveGoals"].isEnabled)
        app.buttons["saveGoals"].tap()
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["targetProtein"].label.contains("150"))
        XCTAssertTrue(app.buttons["targetFat"].label.contains("83"))
        let carbs = app.buttons["targetCarbs"].label
        XCTAssertTrue(carbs.contains("412") || carbs.contains("413"), carbs)
    }

    func testManualMealEditDeleteAndGoalSave() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        app.launch()
        XCTAssertTrue(app.buttons["addManually"].waitForExistence(timeout: 15))
        app.buttons["addManually"].tap()
        let name = app.textFields["foodName0"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Toast")
        replace(app.textFields["foodCalories0"], with: "200")
        app.buttons["saveManualMeal"].tap()
        XCTAssertTrue(app.buttons["mealCard"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["dailyCalories"].label.contains("200"))
        app.buttons["Dismiss"].firstMatch.tap()
        app.buttons["mealCard"].firstMatch.tap()
        reveal(app.buttons["editMealManually"], in: app)
        app.buttons["editMealManually"].tap()
        XCTAssertTrue(app.buttons["saveManualMeal"].waitForExistence(timeout: 5))
        replace(app.textFields["foodCalories0"], with: "300")
        app.buttons["saveManualMeal"].tap()
        XCTAssertTrue(app.buttons["undoChange"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["dailyCalories"].label.contains("300"))
        app.buttons["Dismiss"].firstMatch.tap()
        reveal(app.buttons["deleteMeal"], in: app)
        app.buttons["deleteMeal"].tap()
        app.buttons["Delete meal"].tap()
        XCTAssertTrue(app.staticTexts["No meals logged"].waitForExistence(timeout: 5))
        app.buttons["undoChange"].tap()
        XCTAssertTrue(app.buttons["mealCard"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["tabProfile"].tap()
        app.buttons["targetCalories"].tap()
        XCTAssertTrue(app.buttons["saveGoals"].waitForExistence(timeout: 5))
        replace(app.textFields["goalCalories"], with: "2400")
        app.buttons["saveGoals"].tap()
        XCTAssertTrue(app.buttons["targetCalories"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["targetCalories"].label.contains("2,400"))
    }

    func testLiveAIFromNativeApp() throws {
        guard ProcessInfo.processInfo.environment["MACRO_TEST_LIVE_AI"] == "1" else {
            throw XCTSkip("Opt in with MACRO_TEST_LIVE_AI=1; this test makes a real API request.")
        }
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--live-ai"]
        app.launch()
        XCTAssertTrue(app.buttons["typeMeal"].waitForExistence(timeout: 15))
        app.buttons["typeMeal"].tap()
        let text = app.textViews["mealDescription"]
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        text.tap()
        text.typeText("I ate one medium banana and 170 grams plain nonfat Greek yogurt.")
        submitMeal(app)
        XCTAssertTrue(app.buttons["mealCard"].firstMatch.waitForExistence(timeout: 180))
        XCTAssertFalse(app.staticTexts["dailyCalories"].label.hasPrefix("0 "))
        app.buttons["Dismiss"].firstMatch.tap()
        app.buttons["mealCard"].firstMatch.tap()
        attach(app, "Live OpenAI meal")
        app.buttons["editMeal"].tap()
        let correction = app.textViews["mealDescription"]
        XCTAssertTrue(correction.waitForExistence(timeout: 5))
        correction.tap()
        correction.typeText("Correction: I only ate half of each food in this meal. Keep everything else unchanged.")
        submitMeal(app)
        XCTAssertTrue(app.buttons["undoChange"].waitForExistence(timeout: 180))
        XCTAssertEqual(app.buttons.matching(identifier: "mealCard").count, 1)
        attach(app, "Live OpenAI correction")
    }

    func testHostedConnectionSettings() throws {
        guard ProcessInfo.processInfo.environment["MACRO_TEST_LIVE_AI"] == "1" else {
            throw XCTSkip("Opt in after provisioning the hosted verification credential.")
        }
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--live-ai"]
        app.launch()
        XCTAssertTrue(app.buttons["typeMeal"].waitForExistence(timeout: 15))
        app.buttons["tabProfile"].tap()
        app.buttons["apiConnection"].tap()
        XCTAssertTrue(app.textFields["API URL"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["API URL"].value as? String, "https://macro-voice-api-production.up.railway.app")
        app.buttons["Check connection"].tap()
        XCTAssertTrue(app.staticTexts["Connected"].waitForExistence(timeout: 30))
        attach(app, "Hosted API connection")
        app.buttons["Cancel"].tap()
    }

    func testLargeTypeNavigation() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        XCTAssertTrue(app.buttons["typeMeal"].waitForExistence(timeout: 15))
        attach(app, "Large type Home")
        XCTAssertTrue(app.buttons["addMeal"].isHittable)
        XCTAssertTrue(app.buttons["tabWorkout"].isHittable)
        app.buttons["tabProfile"].tap()
        XCTAssertTrue(app.buttons["targetCalories"].waitForExistence(timeout: 5))
        attach(app, "Large type Profile")
        app.buttons["targetCalories"].tap()
        XCTAssertTrue(app.buttons["saveGoals"].waitForExistence(timeout: 5))
        app.buttons["Cancel"].tap()
    }

    func testPhysicalRecordingSheetProducesUsableAudio() throws {
        guard ProcessInfo.processInfo.environment["MACRO_TEST_AUDIO"] == "1" else {
            throw XCTSkip("Opt in with MACRO_TEST_AUDIO=1 for a four-second microphone check; no audio is uploaded.")
        }
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        app.launch()
        XCTAssertTrue(app.buttons["typeMeal"].waitForExistence(timeout: 15))
        app.buttons["typeMeal"].tap()
        XCTAssertTrue(app.buttons["recordMeal"].waitForExistence(timeout: 5))
        app.buttons["recordMeal"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["recordingInput"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 4)
        attach(app, "Microphone recording")
        app.buttons["stopRecording"].tap()
        XCTAssertTrue(app.buttons["sendMeal"].waitForExistence(timeout: 10))
        let ready = NSPredicate(format: "enabled == true")
        expectation(for: ready, evaluatedWith: app.buttons["sendMeal"])
        waitForExpectations(timeout: 10)
        app.buttons["sendMeal"].tap()
        XCTAssertTrue(app.buttons["mealCard"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["dailyCalories"].label.contains("205"))
    }

    private func submitMeal(_ app: XCUIApplication) {
        let button = app.buttons["sendMeal"]
        XCTAssertTrue(button.isHittable)
        // The default activation point can miss this keyboard-resized sheet.
        button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<4 {
            if element.exists && element.frame.maxY < app.frame.height - 180 && element.frame.minY > 80 { return }
            app.swipeUp()
        }
    }

    private func replace(_ field: XCUIElement, with text: String) {
        field.tap()
        let current = field.value as? String ?? ""
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count) + text)
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
