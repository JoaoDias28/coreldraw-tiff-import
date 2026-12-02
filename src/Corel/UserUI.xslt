<?xml version="1.0" encoding="UTF-8"?>
<xsl:stylesheet version="1.0" xmlns:xsl="http://www.w3.org/1999/XSL/Transform"
                xmlns:frmwrk="Corel Framework Data">
  <xsl:output method="xml" encoding="UTF-8"/>
  <frmwrk:uiconfig>
    <frmwrk:applicationInfo userConfiguration="true"/>
    <frmwrk:compositeNode xPath="/uiConfig/commandBars/commandBarData[@guid='2cfa7035-cbef-4276-b686-adb4f77c80d6']"/>
    <frmwrk:compositeNode xPath="/uiConfig/frame"/>
  </frmwrk:uiconfig>

  <xsl:template match="@* | node()">
    <xsl:copy><xsl:apply-templates select="@* | node()"/></xsl:copy>
  </xsl:template>

  <xsl:template match="uiConfig/commandBars/commandBarData[@guid='2cfa7035-cbef-4276-b686-adb4f77c80d6']/*[self::menu or self::container][not(container)] |
                       uiConfig/commandBars/commandBarData[@guid='2cfa7035-cbef-4276-b686-adb4f77c80d6']/container/container">
    <xsl:copy>
      <xsl:apply-templates select="@* | node()"/>
      <xsl:if test="not(item[@guidRef='222b2e31-fa9a-4410-9077-7eb1fd32849e'])">
        <item guidRef="222b2e31-fa9a-4410-9077-7eb1fd32849e"/>
      </xsl:if>
    </xsl:copy>
  </xsl:template>
</xsl:stylesheet>
