extension ConnectionMenu.Command {
    public var title: LocalizedText {
        switch self {
        case .connect: SessionButton.connect.title
        case .showDesktop: WindowCommand.showDesktop
        // Only "Cancel" would look like closing the menu.
        case .cancel: "Cancel Connecting"
        case .disconnect: SessionButton.disconnect.title
        case .edit: ConnectionCommand.editConnection.title
        case .duplicate: "Duplicate Connection"
        case .delete: ProfileEditor.Action.delete.title
        }
    }
}
