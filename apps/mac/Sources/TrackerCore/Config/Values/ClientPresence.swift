extension ConfigDocument {
  public var hasClients: Bool { !clients.isEmpty }

  public var hasActiveClients: Bool { clients.contains { !$0.archived } }
}
