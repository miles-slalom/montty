// ABOUTME: Tests how an app's display name decides the files it owns -- its session directory and
// ABOUTME: its control socket -- so two differently named builds can run at once without sharing any.
import Foundation
import Testing

struct AppIdentityTests {
    @Test func theStockNameKeepsTheStockPaths() {
        let identity = AppIdentity(displayName: "Montty")

        #expect(identity.sessionDirectoryName == "montty")
        #expect(identity.socketFileName == "montty-hook.sock")
    }

    @Test func aForkNameGetsItsOwnPaths() {
        let identity = AppIdentity(displayName: "Montty-miles")

        #expect(identity.sessionDirectoryName == "montty-miles")
        #expect(identity.socketFileName == "montty-miles-hook.sock")
    }

    @Test func twoNamesNeverShareAPath() {
        let stock = AppIdentity(displayName: "Montty")
        let fork = AppIdentity(displayName: "Montty-miles")

        #expect(stock.sessionDirectoryName != fork.sessionDirectoryName)
        #expect(stock.socketFileName != fork.socketFileName)
        // The lock file is the socket's name plus a suffix, so it cannot be shared either.
        #expect(InstanceLock.path(forSocket: stock.socketFileName) != InstanceLock.path(forSocket: fork.socketFileName))
    }

    @Test func caseAndSpacesBecomeOneSafeFileName() {
        #expect(AppIdentity(displayName: "Montty (Miles)").sessionDirectoryName == "montty-miles")
        #expect(AppIdentity(displayName: "  Montty   Work  ").sessionDirectoryName == "montty-work")
        #expect(AppIdentity(displayName: "MONTTY").sessionDirectoryName == "montty")
    }

    @Test func anythingThatIsNotLettersOrDigitsIsDropped() {
        // A name is a label, but it ends up in a path, so it must not be able to leave its directory.
        let hostile = AppIdentity(displayName: "../../etc/Montty\n\0x")
        let slug = hostile.sessionDirectoryName

        #expect(!slug.contains("/"))
        #expect(!slug.contains(".."))
        #expect(slug == "etc-montty-x")
        #expect(!hostile.socketFileName.contains("/"))
    }

    @Test func aNameWithNothingUsableFallsBackToTheStockName() {
        #expect(AppIdentity(displayName: "").sessionDirectoryName == "montty")
        #expect(AppIdentity(displayName: "///").sessionDirectoryName == "montty")
        #expect(AppIdentity(displayName: "日本語").sessionDirectoryName == "montty")
    }

    @Test func theDisplayNameIsKeptAsGiven() {
        #expect(AppIdentity(displayName: "Montty-miles").displayName == "Montty-miles")
    }

    @Test func aMissingNameIsTheStockApp() {
        #expect(AppIdentity(displayName: nil) == AppIdentity.stock)
        #expect(AppIdentity.stock.displayName == "Montty")
    }

    // MARK: where the session lives

    @Test func theSessionDirectoryFollowsTheIdentity() {
        let stock = SessionStore.resolveDirectory(environment: [:], identity: .stock)
        let fork = SessionStore.resolveDirectory(environment: [:], identity: AppIdentity(displayName: "Montty-miles"))

        #expect(stock.lastPathComponent == "montty")
        #expect(fork.lastPathComponent == "montty-miles")
        #expect(stock.deletingLastPathComponent() == fork.deletingLastPathComponent())
    }

    @Test func theEnvironmentStillOverridesTheIdentity() {
        let dir = SessionStore.resolveDirectory(
            environment: ["MONTTY_SESSION_DIR": "/tmp/somewhere"], identity: AppIdentity(displayName: "Montty-miles")
        )
        #expect(dir.path == "/tmp/somewhere")
    }

    // MARK: where the socket lives

    @Test func theSocketPathFollowsTheIdentityAndTheEnvironmentOverridesIt() {
        let fork = AppIdentity(displayName: "Montty-miles")

        #expect(fork.socketPath(environment: [:], temporaryDirectory: "/var/tmp/") == "/var/tmp/montty-miles-hook.sock")
        #expect(fork.socketPath(environment: ["MONTTY_SOCKET": "/tmp/x.sock"], temporaryDirectory: "/var/tmp/")
            == "/tmp/x.sock")
        #expect(fork.socketPath(environment: ["MONTTY_SOCKET": ""], temporaryDirectory: "/var/tmp/")
            == "/var/tmp/montty-miles-hook.sock")
    }
}
