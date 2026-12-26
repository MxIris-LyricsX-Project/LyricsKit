import Foundation

struct NetEaseResponseSingleLyrics: Decodable {
    let lrc: Lyric?
    let klyric: Lyric?
    let tlyric: Lyric?
    let lyricUser: User?
    let yrc: Lyric?
    /// The translation timed to `yrc`. `tlyric` is timed to `lrc`, whose lines
    /// start at slightly different times.
    let ytlrc: Lyric?
    // let sgc: Bool
    // let sfy: Bool
    // let qfy: Bool
    // let code: Int
    // let transUser: User
    // 

    struct User: Decodable {
        let nickname: String

        // let id: Int
        // let status: Int
        // let demand: Int
        // let userid: Int
        // let uptime: Int
        // 
    }

    struct Lyric: Decodable {
        let lyric: String?

        // let version: Int
        // 
    }
}
