struct Certificate: Equatable {
  let name: String
  let hash: String
}

struct SignedBundle {
  let build: String
  let identifier: String
  let certificate: Certificate?
}
