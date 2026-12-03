<?xml version="1.0" encoding="UTF-8"?>
<xsl:stylesheet version="1.0" xmlns:xsl="http://www.w3.org/1999/XSL/Transform"
                xmlns:frmwrk="Corel Framework Data">
  <xsl:output method="xml" encoding="UTF-8"/>
  <frmwrk:uiconfig>
    <frmwrk:applicationInfo userConfiguration="true"/>
  </frmwrk:uiconfig>

  <xsl:template match="@* | node()">
    <xsl:copy><xsl:apply-templates select="@* | node()"/></xsl:copy>
  </xsl:template>

  <xsl:template match="uiConfig/items">
    <xsl:copy>
      <xsl:apply-templates select="@* | node()"/>
      <xsl:if test="not(itemData[@guid='222b2e31-fa9a-4410-9077-7eb1fd32849e'])">
        <itemData guid="222b2e31-fa9a-4410-9077-7eb1fd32849e"
                  dynamicCommand="ImportarTIFF.TiffImport.ImportarComoTIFF"
                  dynamicCategory="2cc24a3e-fe24-4708-9a74-9c75406eebcd"
                  userCaption="Importar como TIFF..."
                  userToolTip="Converte um PDF, AI ou EPS e importa as imagens TIFF."/>
      </xsl:if>
      <xsl:if test="not(itemData[@guid='146855cf-2bd4-45f9-91a6-f006ddadf23a'])">
        <itemData guid="146855cf-2bd4-45f9-91a6-f006ddadf23a"
                  dynamicCommand="ImportarTIFF.TiffImport.ImportarPDFEditavel"
                  dynamicCategory="2cc24a3e-fe24-4708-9a74-9c75406eebcd"
                  userCaption="Importar PDF editável..."
                  userToolTip="Importa páginas de PDF ou Illustrator como objetos editáveis."/>
      </xsl:if>
    </xsl:copy>
  </xsl:template>
</xsl:stylesheet>
