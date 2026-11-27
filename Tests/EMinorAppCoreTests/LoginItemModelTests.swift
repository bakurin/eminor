#if os(macOS)
    import Testing

    @testable import EMinorAppCore

    @MainActor
    struct LoginItemModelTests {
        @Test
        func enablingRegistersAndShowsNoCaption() {
            let service = FakeLoginItemService(status: .disabled)
            let model = LoginItemModel(service: service)
            #expect(!model.isEnabled)

            model.setEnabled(true)

            #expect(service.registerCount == 1)
            #expect(model.isEnabled)
            #expect(model.caption == nil)
        }

        @Test
        func statusRequiringApprovalShowsCaptionWithCheckboxOn() {
            let service = FakeLoginItemService(status: .disabled)
            service.statusAfterRegister = .requiresApproval
            let model = LoginItemModel(service: service)

            model.setEnabled(true)

            #expect(model.isEnabled)
            #expect(model.caption == .requiresApproval)
        }

        @Test
        func registerThatLeavesTheItemMissingShowsFailure() {
            let service = FakeLoginItemService(status: .disabled)
            service.statusAfterRegister = .notFound
            let model = LoginItemModel(service: service)

            model.setEnabled(true)

            #expect(!model.isEnabled)
            #expect(model.caption == .failed)
        }

        @Test
        func initialStatusRequiringApprovalShowsCaption() {
            let model = LoginItemModel(service: FakeLoginItemService(status: .requiresApproval))
            #expect(model.isEnabled)
            #expect(model.caption == .requiresApproval)
        }

        @Test
        func missingItemShowsCheckboxOffWithoutCaption() {
            let model = LoginItemModel(service: FakeLoginItemService(status: .notFound))
            #expect(!model.isEnabled)
            #expect(model.caption == nil)
        }

        @Test
        func failingRegisterShowsFailureAndRereadsStatus() {
            let service = FakeLoginItemService(status: .disabled)
            service.registerError = FakeLoginItemService.Failure()
            let model = LoginItemModel(service: service)

            service.status = .requiresApproval
            model.setEnabled(true)

            #expect(model.caption == .failed)
            #expect(model.status == .requiresApproval)
            #expect(model.isEnabled)
        }

        @Test
        func failingUnregisterShowsFailureAndKeepsCheckboxOn() {
            let service = FakeLoginItemService(status: .enabled)
            service.unregisterError = FakeLoginItemService.Failure()
            let model = LoginItemModel(service: service)

            model.setEnabled(false)

            #expect(model.caption == .failed)
            #expect(model.isEnabled)
        }

        @Test
        func successAfterFailureClearsCaption() {
            let service = FakeLoginItemService(status: .disabled)
            service.registerError = FakeLoginItemService.Failure()
            let model = LoginItemModel(service: service)
            model.setEnabled(true)

            service.registerError = nil
            model.setEnabled(true)

            #expect(model.caption == nil)
            #expect(model.isEnabled)
        }

        @Test
        func disablingUnregisters() {
            let service = FakeLoginItemService(status: .enabled)
            let model = LoginItemModel(service: service)

            model.setEnabled(false)

            #expect(service.unregisterCount == 1)
            #expect(!model.isEnabled)
        }

        @Test
        func refreshPicksUpChangesMadeInSystemSettings() {
            let service = FakeLoginItemService(status: .requiresApproval)
            let model = LoginItemModel(service: service)

            service.status = .enabled
            model.refresh()
            #expect(model.status == .enabled)
            #expect(model.caption == nil)

            service.status = .disabled
            model.refresh()
            #expect(!model.isEnabled)
        }

        @Test
        func openSystemSettingsIsForwarded() {
            let service = FakeLoginItemService()
            LoginItemModel(service: service).openSystemSettings()
            #expect(service.openSystemSettingsCount == 1)
        }
    }
#endif
