// Ends a request that has no answer after this time, in milliseconds. Safari 15 has no AbortSignal.timeout.
export const endsIn = ms => {
  const request = new AbortController()
  setTimeout(() => request.abort(), ms)
  return request.signal
}
