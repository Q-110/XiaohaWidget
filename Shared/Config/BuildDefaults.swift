import Foundation

/**
 * 编译期注入的协议默认配置 留空时在手机端导入或填写
 */
enum BuildDefaults {
    static let defaultHost = "https://switchpowerapi.hellobike.com"
    static let defaultCityCode = "0371"
    static let defaultVersion = "2.1.1"
    static let defaultAppVersion = "8.0.75"
    static let defaultAppGroup = "group.com.xiaoha.battery"
    static let aesKey = ""
    static let signKey = ""
}
