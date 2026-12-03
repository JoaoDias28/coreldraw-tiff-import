<?xml version="1.0" encoding="UTF-8"?>
<xsl:stylesheet version="1.0" xmlns:xsl="http://www.w3.org/1999/XSL/Transform"
                xmlns:frmwrk="Corel Framework Data">
  <xsl:output method="xml" encoding="UTF-8"/>
  <frmwrk:uiconfig>
    <frmwrk:applicationInfo userConfiguration="true"/>
    <frmwrk:compositeNode xPath="/uiConfig/commandBars/commandBarData[@guid='2cfa7035-cbef-4276-b686-adb4f77c80d6']"/>
    <frmwrk:compositeNode xPath="/uiConfig/frame"/>
  </frmwrk:uiconfig>

  <xsl:variable name="upper" select="'ABCDEF'"/>
  <xsl:variable name="lower" select="'abcdef'"/>
  <xsl:variable name="import" select="'785c273f-c462-4f02-9ee4-c354018e0878'"/>
  <xsl:variable name="open" select="'f5a570a9-645e-4abb-a70b-6a45e2a18ef2'"/>
  <xsl:variable name="importTiff" select="'222b2e31-fa9a-4410-9077-7eb1fd32849e'"/>

  <xsl:template match="@* | node()">
    <xsl:copy><xsl:apply-templates select="@* | node()"/></xsl:copy>
  </xsl:template>

  <xsl:template match="uiConfig/commandBars/commandBarData[@guid='2cfa7035-cbef-4276-b686-adb4f77c80d6']/*[self::menu or self::container][not(container)] |
                       uiConfig/commandBars/commandBarData[@guid='2cfa7035-cbef-4276-b686-adb4f77c80d6']/container/container">
    <xsl:variable name="existing" select="item[translate(@guidRef, $upper, $lower) = $importTiff]"/>
    <xsl:variable name="standardImport" select="item[translate(@guidRef, $upper, $lower) = $import][1]"/>
    <xsl:variable name="anchor" select="$standardImport | item[translate(@guidRef, $upper, $lower) = $open][1][not($standardImport)]"/>
    <xsl:copy>
      <xsl:apply-templates select="@*"/>
      <xsl:choose>
        <xsl:when test="$anchor">
          <xsl:for-each select="node()[not(self::item[translate(@guidRef, $upper, $lower) = $importTiff])]">
            <xsl:apply-templates select="."/>
            <xsl:if test="generate-id() = generate-id($anchor)">
              <xsl:choose>
                <xsl:when test="$existing"><xsl:copy-of select="$existing[1]"/></xsl:when>
                <xsl:otherwise><item guidRef="{$importTiff}"/></xsl:otherwise>
              </xsl:choose>
            </xsl:if>
          </xsl:for-each>
        </xsl:when>
        <xsl:otherwise>
          <xsl:apply-templates select="node()"/>
          <xsl:if test="not($existing)"><item guidRef="{$importTiff}"/></xsl:if>
        </xsl:otherwise>
      </xsl:choose>
    </xsl:copy>
  </xsl:template>
</xsl:stylesheet>
