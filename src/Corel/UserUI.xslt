<?xml version="1.0" encoding="UTF-8"?>
<xsl:stylesheet version="1.0" xmlns:xsl="http://www.w3.org/1999/XSL/Transform"
                xmlns:frmwrk="Corel Framework Data" exclude-result-prefixes="frmwrk">
  <xsl:output method="xml" encoding="UTF-8"/>
  <frmwrk:uiconfig>
    <frmwrk:applicationInfo userConfiguration="true"/>
    <frmwrk:compositeNode xPath="/uiConfig/commandBars/commandBarData[@guid='2cfa7035-cbef-4276-b686-adb4f77c80d6']"/>
    <frmwrk:compositeNode xPath="/uiConfig/frame"/>
  </frmwrk:uiconfig>

  <xsl:key name="itemByGuid" match="uiConfig/items/itemData"
           use="translate(@guid, 'ABCDEF', 'abcdef')"/>
  <xsl:variable name="upper" select="'ABCDEFGHIJKLMNOPQRSTUVWXYZ'"/>
  <xsl:variable name="lower" select="'abcdefghijklmnopqrstuvwxyz'"/>
  <xsl:variable name="import" select="'785c273f-c462-4f02-9ee4-c354018e0878'"/>
  <xsl:variable name="open" select="'f5a570a9-645e-4abb-a70b-6a45e2a18ef2'"/>
  <xsl:variable name="new" select="'fa65d0c1-879b-4ef5-9465-af09e00e91ab'"/>
  <xsl:variable name="importTiff" select="'222b2e31-fa9a-4410-9077-7eb1fd32849e'"/>
  <xsl:variable name="macro" select="'importartiff.tiffimport.importarcomotiff'"/>
  <xsl:variable name="importEditable" select="'146855cf-2bd4-45f9-91a6-f006ddadf23a'"/>
  <xsl:variable name="editableMacro" select="'importartiff.tiffimport.importarpdfeditavel'"/>

  <xsl:template match="@* | node()">
    <xsl:copy><xsl:apply-templates select="@* | node()"/></xsl:copy>
  </xsl:template>

  <xsl:template match="uiConfig/commandBars/commandBarData[@guid='2cfa7035-cbef-4276-b686-adb4f77c80d6']/menu |
                       uiConfig/commandBars/commandBarData[@guid='2cfa7035-cbef-4276-b686-adb4f77c80d6']/container[not(container)] |
                       uiConfig/commandBars/commandBarData[@guid='2cfa7035-cbef-4276-b686-adb4f77c80d6']/container/container">
    <xsl:variable name="existingTiff" select="item[translate(@guidRef, $upper, $lower) = $importTiff or
      translate(key('itemByGuid', translate(@guidRef, $upper, $lower))/@dynamicCommand, $upper, $lower) = $macro]"/>
    <xsl:variable name="existingEditable" select="item[translate(@guidRef, $upper, $lower) = $importEditable or
      translate(key('itemByGuid', translate(@guidRef, $upper, $lower))/@dynamicCommand, $upper, $lower) = $editableMacro]"/>
    <xsl:variable name="existing" select="$existingTiff | $existingEditable"/>
    <xsl:variable name="standardImport" select="item[translate(@guidRef, $upper, $lower) = $import][1]"/>
    <xsl:variable name="standardOpen" select="item[translate(@guidRef, $upper, $lower) = $open][1]"/>
    <xsl:variable name="anchor" select="$standardImport | $standardOpen[not($standardImport)] |
      item[translate(@guidRef, $upper, $lower) = $new][1][not($standardImport or $standardOpen)]"/>
    <xsl:variable name="remaining" select="node()[count(. | $existing) > count($existing)]"/>
    <xsl:variable name="firstCommand" select="$remaining[self::item or self::container[@guidRef]][1]"/>
    <xsl:variable name="command">
      <xsl:choose>
        <xsl:when test="$existingTiff"><xsl:copy-of select="$existingTiff[1]"/></xsl:when>
        <xsl:otherwise><item guidRef="{$importTiff}"/></xsl:otherwise>
      </xsl:choose>
      <xsl:choose>
        <xsl:when test="$existingEditable"><xsl:copy-of select="$existingEditable[1]"/></xsl:when>
        <xsl:otherwise><item guidRef="{$importEditable}"/></xsl:otherwise>
      </xsl:choose>
    </xsl:variable>
    <xsl:copy>
      <xsl:apply-templates select="@*"/>
      <xsl:for-each select="$remaining">
        <xsl:if test="not($anchor) and generate-id() = generate-id($firstCommand)">
          <xsl:copy-of select="$command"/>
        </xsl:if>
        <xsl:apply-templates select="."/>
        <xsl:if test="generate-id() = generate-id($anchor)">
          <xsl:copy-of select="$command"/>
        </xsl:if>
      </xsl:for-each>
      <xsl:if test="not($anchor or $firstCommand)"><xsl:copy-of select="$command"/></xsl:if>
    </xsl:copy>
  </xsl:template>
</xsl:stylesheet>
