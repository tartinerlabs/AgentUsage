//
//  CredentialProvider.swift
//  AgentUsage
//

import Foundation

/// Protocol for loading Claude OAuth credentials across platforms
protocol CredentialProvider: Actor {
    func loadCredentials() async throws -> ClaudeOAuthCredentials
}

/// Errors related to credential loading
enum CredentialError: LocalizedError {
    case fileNotFound
    case invalidFormat
    case missingOAuth
    /// `at` is when the token expired, which tells one lapse from the next.
    case expired(at: Date? = nil)
    case missingScope
    case keychainNotFound
    case keychainError(OSStatus)

    var errorDescription: String? {
        switch self {
        case .fileNotFound:
            return "Credentials not found. Please run 'claude' CLI first to authenticate."
        case .invalidFormat:
            return "Invalid credentials format."
        case .missingOAuth:
            return "No OAuth credentials found. Please authenticate with Claude CLI."
        case .expired:
            #if os(macOS)
            return "Open claude in Terminal to resume live limits. The Claude desktop app signs in separately and can't renew them."
            #else
            return "Credentials have expired. Please re-authenticate with Claude CLI."
            #endif
        case .missingScope:
            return "Missing required 'user:profile' scope."
        case .keychainNotFound:
            #if os(iOS)
            return "Credentials not found in sync. Please open Agent Usage on your Mac first."
            #else
            return "Credentials not found in Keychain."
            #endif
        case .keychainError(let status):
            return "Keychain error: \(status)"
        }
    }
}

/// Credentials for SwiftUI previews: always missing, so a preview never reads the
/// Keychain token or spends real Claude quota.
actor PreviewCredentialProvider: CredentialProvider {
    func loadCredentials() async throws -> ClaudeOAuthCredentials {
        throw CredentialError.missingOAuth
    }
}
