import BriscadCore
import BriscadGeometry
import Foundation
import Observation

/// The live, observable document. All mutation goes through `perform`, which
/// produces a `Transaction`, applies it, and registers undo/redo.
@MainActor
@Observable
public final class Document {
    public private(set) var model: Model
    /// Increments on every applied transaction, undo or redo. Cheap change signal.
    public private(set) var generation: Int = 0
    public private(set) var history: [Transaction] = []
    @ObservationIgnored public weak var undoManager: UndoManager?
    /// Copy of the model for readers off the main actor (file saving runs on a background
    /// queue). Kept in step with every change under a lock.
    @ObservationIgnored private let mirrorLock = NSLock()
    @ObservationIgnored nonisolated(unsafe) private var mirror: Model

    /// Nonisolated so document wrappers can construct it off the main actor (file loading).
    public nonisolated init(model: Model = Model()) {
        // Assign the macro's backing storage: the observable accessor is main-actor isolated.
        self._model = model
        self.mirror = model
    }

    /// The latest model, readable from any thread (for snapshots and saving).
    public nonisolated var latestModel: Model {
        mirrorLock.withLock { mirror }
    }

    private func syncMirror() {
        let m = model
        mirrorLock.withLock { mirror = m }
    }

    /// Runs `body` against a transaction builder; applies and records the result.
    /// Returns the transaction, or nil if nothing changed.
    @discardableResult
    public func perform(_ name: String, _ body: (inout TransactionBuilder) throws -> Void) rethrows -> Transaction? {
        var builder = TransactionBuilder(model: model, name: name)
        try body(&builder)
        builder.resolveDependencies()
        let (newModel, tx) = builder.finish()
        guard !tx.isEmpty else { return nil }
        model = newModel
        commit(tx)
        return tx
    }

    private func commit(_ tx: Transaction) {
        history.append(tx)
        generation += 1
        syncMirror()
        registerUndo(for: tx)
    }

    private func registerUndo(for tx: Transaction) {
        guard let um = undoManager else { return }
        withUndoGroup(um) {
            um.registerUndo(withTarget: self) { doc in
                MainActor.assumeIsolated { doc.revert(tx) }
            }
            um.setActionName(tx.name)
        }
    }

    /// AppKit groups registrations per run-loop event. Without a run loop (tests,
    /// scripts) `groupsByEvent` is false and each transaction needs its own group.
    private func withUndoGroup(_ um: UndoManager, _ body: () -> Void) {
        let explicit = !um.groupsByEvent && um.groupingLevel == 0
        if explicit { um.beginUndoGrouping() }
        body()
        if explicit { um.endUndoGrouping() }
    }

    /// Applies the inverse of `tx` and registers the redo.
    public func revert(_ tx: Transaction) {
        let inverse = tx.inverse
        inverse.apply(to: &model)
        history.append(inverse)
        generation += 1
        syncMirror()
        guard let um = undoManager else { return }
        withUndoGroup(um) {
            um.registerUndo(withTarget: self) { doc in
                MainActor.assumeIsolated { doc.reapply(tx) }
            }
            um.setActionName(tx.name)
        }
    }

    private func reapply(_ tx: Transaction) {
        tx.apply(to: &model)
        commit(tx)
    }

    /// Replaces the whole model without undo (used on load and revert-to-saved).
    public func replaceModel(_ model: Model) {
        self.model = model
        generation += 1
        syncMirror()
        history.removeAll()
        undoManager?.removeAllActions(withTarget: self)
    }
}
