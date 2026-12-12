// MIT License
//
// Copyright (c) 2015-present Vladimir Kazantsev
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in all
// copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
// SOFTWARE.

import Foundation
import Testing
import UIExtensions

private enum TestError: Error, Equatable {
	case failed
	case fallback
}

// MARK: - withSafeContinuation

@Test
func `SafeContinuation resumes synchronously with value`() async {
	let result = await withSafeContinuation( defaultValue: 0 ) { continuation in
		continuation.resume( returning: 42 )
	}

	#expect( result == 42 )
}

@Test
func `SafeContinuation resumes asynchronously with value`() async {
	let result = await withSafeContinuation( defaultValue: 0 ) { continuation in
		Task {
			try? await Task.sleep( milliseconds: 10 )
			continuation.resume( returning: 7 )
		}
	}

	#expect( result == 7 )
}

@Test
func `SafeContinuation resumes with Result`() async {
	let result = await withSafeContinuation( defaultValue: "default" ) { continuation in
		continuation.resume( with: .success( "ok" ) )
	}

	#expect( result == "ok" )
}

@Test
func `SafeContinuation supports Void resume`() async {
	await withSafeContinuation( defaultValue: () ) { continuation in
		continuation.resume()
	}
}

@Test
func `SafeContinuation ignores duplicate resumes and keeps first value`() async {
	let result = await withSafeContinuation( defaultValue: 0 ) { continuation in
		continuation.resume( returning: 1 )
		continuation.resume( returning: 2 )
		continuation.resume( returning: 3 )
	}

	#expect( result == 1 )
}

@Test
func `SafeContinuation resumes with defaultValue when dropped`() async {
	let result = await withSafeContinuation( defaultValue: 99 ) { _ in
		// Intentionally do not resume.
	}

	#expect( result == 99 )
}

@Test
func `SafeContinuation resumes with defaultValue when dropped asynchronously`() async {
	let result = await withSafeContinuation( defaultValue: "fallback" ) { continuation in
		Task {
			// Retain the continuation briefly, then release without resuming.
			try? await Task.sleep( milliseconds: 10 )
			_ = continuation
		}
	}

	#expect( result == "fallback" )
}

@Test
func `SafeContinuation handles concurrent resumes safely`() async {
	let values = Array( 1 ... 50 )

	let result = await withSafeContinuation( defaultValue: 0 ) { continuation in
		Task {
			await withTaskGroup( of: Void.self ) { group in
				for value in values {
					group.addTask {
						continuation.resume( returning: value )
					}
				}
			}
		}
	}

	#expect( values.contains( result ) )
}

@MainActor
@Test
func `SafeContinuation body inherits the main actor`() async {
	let result = await withSafeContinuation( defaultValue: false ) { continuation in
		MainActor.assertIsolated()
		continuation.resume( returning: true )
	}

	#expect( result )
}

private actor IsolationActor {
	var called = false

	func run() async -> Bool {
		await withSafeContinuation( defaultValue: false ) { continuation in
			self.assertIsolated()
			self.called = true
			continuation.resume( returning: true )
		}
	}
}

@Test
func `SafeContinuation body inherits the calling actor`() async {
	let actor = IsolationActor()

	let result = await actor.run()

	#expect( result )
	#expect( await actor.called )
}

// MARK: - withSafeThrowingContinuation

@Test
func `SafeThrowingContinuation resumes with value`() async throws {
	let result = try await withSafeThrowingContinuation { continuation in
		continuation.resume( returning: "hello" )
	}

	#expect( result == "hello" )
}

@Test
func `SafeThrowingContinuation resumes with thrown error`() async {
	await #expect( throws: TestError.failed ) {
		let _: Int = try await withSafeThrowingContinuation { continuation in
			continuation.resume( throwing: TestError.failed )
		}
	}
}

@Test
func `SafeThrowingContinuation resumes with typed Result`() async throws {
	let success: Result<Int, TestError> = .success( 123 )
	let value = try await withSafeThrowingContinuation { continuation in
		continuation.resume( with: success )
	}
	#expect( value == 123 )

	let failure: Result<Int, TestError> = .failure( .failed )
	await #expect( throws: TestError.failed ) {
		let _: Int = try await withSafeThrowingContinuation { continuation in
			continuation.resume( with: failure )
		}
	}
}

@Test
func `SafeThrowingContinuation ignores duplicate resumes`() async throws {
	let value = try await withSafeThrowingContinuation { continuation in
		continuation.resume( returning: 10 )
		continuation.resume( throwing: TestError.failed )
		continuation.resume( returning: 20 )
	}
	#expect( value == 10 )

	await #expect( throws: TestError.failed ) {
		let _: Int = try await withSafeThrowingContinuation { continuation in
			continuation.resume( throwing: TestError.failed )
			continuation.resume( returning: 10 )
		}
	}
}

@Test
func `SafeThrowingContinuation throws CancellationError by default when dropped`() async {
	await #expect( throws: CancellationError.self ) {
		let _: Int = try await withSafeThrowingContinuation { _ in
			// Intentionally do not resume.
		}
	}
}

@Test
func `SafeThrowingContinuation throws custom defaultError when dropped`() async {
	await #expect( throws: TestError.fallback ) {
		let _: Int = try await withSafeThrowingContinuation( defaultError: TestError.fallback ) { _ in
			// Intentionally do not resume.
		}
	}
}

@Test
func `SafeThrowingContinuation returns defaultValue when dropped`() async throws {
	let value = try await withSafeThrowingContinuation( defaultValue: 55 ) { _ in
		// Intentionally do not resume.
	}

	#expect( value == 55 )
}

@Test
func `SafeThrowingContinuation uses defaultResult when dropped`() async throws {
	let value = try await withSafeThrowingContinuation( defaultResult: .success( 88 ) ) { _ in
		// Intentionally do not resume.
	}
	#expect( value == 88 )

	await #expect( throws: TestError.fallback ) {
		let _: Int = try await withSafeThrowingContinuation( defaultResult: .failure( TestError.fallback ) ) { _ in
			// Intentionally do not resume.
		}
	}
}

private extension Task where Success == Never, Failure == Never {
	static func sleep( milliseconds: UInt64 ) async throws {
		try await sleep( nanoseconds: milliseconds * 1_000_000 )
	}
}
