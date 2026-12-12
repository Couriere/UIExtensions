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
import os

private let log = Logger(
	subsystem: Bundle.main.bundleIdentifier ?? "UIExtensions",
	category: "SafeContinuation",
)

/// Invokes the passed-in closure with a safe continuation for the current task.
///
/// Use this function as a drop-in replacement for `withCheckedContinuation` when
/// bridging callback-based APIs (such as UI alerts, sheets, or delegate callbacks)
/// where a single invocation cannot be guaranteed statically:
///
/// - Calling `resume` more than once is safely ignored instead of trapping or
///   causing undefined behavior, and logged as an error via `Logger`.
/// - If the continuation is deallocated without ever being resumed, it logs an
///   error via `Logger` and automatically resumes with `defaultValue`,
///   preventing the suspended task from leaking indefinitely.
///
/// The closure runs synchronously on the caller's actor isolation, and the task
/// remains suspended until the continuation is resumed.
///
///     let confirmed = await withSafeContinuation( defaultValue: false ) { continuation in
///         presentAlert(
///             onConfirm: { continuation.resume( returning: true ) },
///             onCancel: { continuation.resume( returning: false ) },
///         )
///     }
///
/// - Parameters:
///   - function: A string identifying the declaration that is the notional
///     source for the continuation, used for error diagnostics.
///   - defaultValue: The value returned if the continuation is deallocated
///     without being resumed.
///   - body: A closure that takes a ``SafeContinuation`` parameter. Call one of
///     its `resume` methods to supply a result for the suspended task.
/// - Returns: The value passed to the first `resume` call, or `defaultValue`
///   if the continuation was deallocated without being resumed.
public nonisolated(nonsending) func withSafeContinuation<T: Sendable>(
	function: String = #function,
	defaultValue: T,
	_ body: ( SafeContinuation<T, Never> ) -> Void,
) async -> T {
	await withUnsafeContinuation { continuation in
		body(
			SafeContinuation(
				continuation,
				defaultResult: .success( defaultValue ),
				function: function,
			),
		)
	}
}

/// Invokes the passed-in closure with a safe throwing continuation for the
/// current task.
///
/// Use this function as a drop-in replacement for `withCheckedThrowingContinuation`
/// when bridging throwing callback-based APIs where a single invocation cannot be
/// guaranteed statically:
///
/// - Calling `resume` more than once is safely ignored and logged as an error.
/// - If the continuation is deallocated without ever being resumed, it logs an
///   error and automatically resumes with `defaultResult`, preventing the
///   suspended task from leaking indefinitely.
///
/// - Parameters:
///   - function: A string identifying the declaration that is the notional
///     source for the continuation, used for error diagnostics.
///   - defaultResult: The result used to resume the continuation if it is
///     deallocated without being resumed.
///   - body: A closure that takes a ``SafeContinuation`` parameter. Call one of
///     its `resume` methods to supply a value or throw an error.
/// - Returns: The value passed to the first `resume` call, or the value from
///   `defaultResult` if the continuation was deallocated without being resumed.
/// - Throws: The error passed to the first `resume` call, or the error from
///   `defaultResult` if the continuation was deallocated without being resumed.
public nonisolated(nonsending) func withSafeThrowingContinuation<T: Sendable>(
	function: String = #function,
	defaultResult: Result<T, any Error>,
	_ body: ( SafeContinuation<T, any Error> ) -> Void,
) async throws -> T {
	try await withUnsafeThrowingContinuation { continuation in
		body(
			SafeContinuation(
				continuation,
				defaultResult: defaultResult,
				function: function,
			),
		)
	}
}

/// Invokes the passed-in closure with a safe throwing continuation that resumes
/// with a default value if deallocated without being resumed.
///
/// - Parameters:
///   - function: A string identifying the declaration that is the notional
///     source for the continuation, used for error diagnostics.
///   - defaultValue: The value returned if the continuation is deallocated
///     without being resumed.
///   - body: A closure that takes a ``SafeContinuation`` parameter.
/// - Returns: The value passed to the first `resume` call, or `defaultValue`
///   if the continuation was deallocated without being resumed.
/// - Throws: The error passed to the first `resume` call.
public nonisolated(nonsending) func withSafeThrowingContinuation<T: Sendable>(
	function: String = #function,
	defaultValue: T,
	_ body: ( SafeContinuation<T, any Error> ) -> Void,
) async throws -> T {
	try await withSafeThrowingContinuation(
		function: function,
		defaultResult: .success( defaultValue ),
		body,
	)
}

/// Invokes the passed-in closure with a safe throwing continuation that throws
/// a default error if deallocated without being resumed.
///
/// When called without `defaultError`, the continuation throws
/// `CancellationError` on deallocation, making this overload a direct drop-in
/// replacement for `withCheckedThrowingContinuation`:
///
///     let data = try await withSafeThrowingContinuation { continuation in
///         loader.fetch { result in
///             continuation.resume( with: result )
///         }
///     }
///
/// - Parameters:
///   - function: A string identifying the declaration that is the notional
///     source for the continuation, used for error diagnostics.
///   - defaultError: The error thrown if the continuation is deallocated
///     without being resumed. Defaults to `CancellationError()`.
///   - body: A closure that takes a ``SafeContinuation`` parameter.
/// - Returns: The value passed to the first `resume` call.
/// - Throws: The error passed to the first `resume` call, or `defaultError`
///   if the continuation was deallocated without being resumed.
public nonisolated(nonsending) func withSafeThrowingContinuation<T: Sendable>(
	function: String = #function,
	defaultError: any Error = CancellationError(),
	_ body: ( SafeContinuation<T, any Error> ) -> Void,
) async throws -> T {
	try await withSafeThrowingContinuation(
		function: function,
		defaultResult: .failure( defaultError ),
		body,
	)
}

/// A mechanism to interface between synchronous and asynchronous code that
/// guarantees the underlying continuation is resumed exactly once.
///
/// `SafeContinuation` mirrors the `resume` interface of `CheckedContinuation`,
/// while safely ignoring duplicate calls and automatically resuming with a
/// fallback result on deallocation.
///
/// Instances are created exclusively by calling
/// ``withSafeContinuation(function:defaultValue:_:)`` or
/// ``withSafeThrowingContinuation(function:defaultResult:_:)``.
public final class SafeContinuation<T: Sendable, E: Error>: Sendable {

	private struct State: Sendable {
		var continuation: UnsafeContinuation<T, E>?
		var defaultResult: Result<T, E>?
	}

	private let state: OSAllocatedUnfairLock<State>
	private let function: String

	fileprivate init(
		_ continuation: UnsafeContinuation<T, E>,
		defaultResult: Result<T, E>,
		function: String,
	) {
		self.state = OSAllocatedUnfairLock(
			initialState: State(
				continuation: continuation,
				defaultResult: defaultResult,
			),
		)
		self.function = function
	}

	/// Resumes the task awaiting the continuation by having it return normally
	/// from its suspension point.
	///
	/// Subsequent calls after the continuation has already been resumed are
	/// safely ignored.
	///
	/// - Parameter value: The value to return from the continuation.
	public func resume( returning value: T ) {
		resume( with: .success( value ) )
	}

	/// Resumes the task awaiting the continuation by having it throw an error
	/// from its suspension point.
	///
	/// Subsequent calls after the continuation has already been resumed are
	/// safely ignored.
	///
	/// - Parameter error: The error to throw from the continuation.
	public func resume( throwing error: E ) {
		resume( with: .failure( error ) )
	}

	/// Resumes the task awaiting the continuation by having it either return
	/// normally or throw an error based on the state of the given `Result`.
	///
	/// Subsequent calls after the continuation has already been resumed are
	/// safely ignored.
	///
	/// - Parameter result: A value to either return or throw from the
	///   continuation.
	public func resume( with result: Result<T, E> ) {
		let continuation = state.withLock { state -> UnsafeContinuation<T, E>? in
			let pending = state.continuation
			state.continuation = nil
			state.defaultResult = nil
			return pending
		}
		guard let continuation else {
			log.error( "SafeContinuation in \(self.function, privacy: .public) tried to resume more than once" )
			return
		}
		continuation.resume( with: result )
	}

	deinit {
		let pending = state.withLock { state -> ( UnsafeContinuation<T, E>, Result<T, E> )? in
			guard let continuation = state.continuation,
			      let defaultResult = state.defaultResult
			else {
				return nil
			}
			state.continuation = nil
			state.defaultResult = nil
			return ( continuation, defaultResult )
		}
		if let ( continuation, defaultResult ) = pending {
			log.error( "SafeContinuation in \(self.function, privacy: .public) was deallocated without resuming; resuming with default result" )
			continuation.resume( with: defaultResult )
		}
	}
}

public extension SafeContinuation where T == Void {

	/// Resumes the task awaiting the continuation by having it return normally
	/// from its suspension point.
	///
	/// Subsequent calls after the continuation has already been resumed are
	/// safely ignored.
	func resume() {
		resume( returning: () )
	}
}

public extension SafeContinuation where E == any Error {

	/// Resumes the task awaiting the continuation by having it either return
	/// normally or throw an error based on the state of the given `Result`.
	///
	/// Subsequent calls after the continuation has already been resumed are
	/// safely ignored.
	///
	/// - Parameter result: A value to either return or throw from the
	///   continuation.
	func resume<Er: Error>( with result: Result<T, Er> ) {
		switch result {
		case .success( let value ):
			resume( returning: value )
		case .failure( let error ):
			resume( throwing: error )
		}
	}
}
